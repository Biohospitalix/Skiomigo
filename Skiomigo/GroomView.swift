import SwiftUI
import SceneKit
import CoreLocation

/// Choix d'une partie de dameuse : domaine et état de la neige.
struct GroomJob: Identifiable {
    var id: String { resort.id+scene.rawValue }
    let resort: Resort
    let map: ResortMap
    let scene: GroomScene
}

extension GroomScene {
    var title: String {
        switch self {
        case .powder: String(localized: "Après la chute de neige")
        case .bumps: String(localized: "Fin de journée")
        }
    }
    var detail: String {
        switch self {
        case .powder: String(localized: "55 cm de neige fraîche sur tout le domaine.")
        case .bumps: String(localized: "Les skieurs ont creusé des bosses partout.")
        }
    }
    var symbol: String { self == .powder ? "snowflake" : "sunset.fill" }
}

/// Partie en cours. Le moteur avance à chaque image, l'affichage cinq fois par seconde.
@MainActor @Observable final class GroomSession {
    struct Board: Equatable {
        var kmh = 0, grade = 0, hectares = 0.0
        var piste: Int?
        var share = 0.0
        var notice: Notice?
    }
    enum Notice { case fast, slipping, outside }
    struct Group: Identifiable {
        let id: Int
        let name: String
        let difficulty: Difficulty
        let runs: [Int]
        let length: Float
    }

    private(set) var board = Board()
    private(set) var ready = false
    private(set) var finished: String?
    var paused = false
    var tiller = true { didSet { shift.machine.tiller = tiller } }
    @ObservationIgnored var steer: Float = 0
    var lever: Float = 0
    @ObservationIgnored let stage: GroomStage
    @ObservationIgnored let plan: GroomPlan
    @ObservationIgnored let groups: [Group]
    @ObservationIgnored private var owner = [Int]()
    @ObservationIgnored private var shift: GroomShift
    @ObservationIgnored private let ground: GroomGround
    @ObservationIgnored private let sound = SkiSound()
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var clock = 0.0
    @ObservationIgnored private var beep = 0.0
    @ObservationIgnored private var saved = 0.0
    @ObservationIgnored private var cheer = 0.0
    @ObservationIgnored private var done = Set<Int>()
    @ObservationIgnored private var auto = false
    @ObservationIgnored var audible = true { didSet { audible && !paused ? sound.start() : sound.stop() } }

    init?(_ job: GroomJob) {
        guard let plan = GroomPlan(job.map) else { return nil }
        self.plan = plan
        ground = GroomGround(plan,job.scene)
        stage = GroomStage(plan: plan,scene: job.scene,lifts: job.map.lifts)
        // Les tronçons du même nom et de la même couleur forment une piste.
        var list = [Group](), known = [String: Int]()
        owner = [Int](repeating: 0,count: plan.runs.count)
        for (i,run) in plan.runs.enumerated() {
            let key = run.name.isEmpty ? "#\(i)" : run.name+run.difficulty.rawValue
            if let g = known[key] {
                let old = list[g]
                list[g] = Group(id: g,name: old.name,difficulty: old.difficulty,runs: old.runs+[i],length: old.length+run.length)
            } else {
                known[key] = list.count
                list.append(Group(id: list.count,name: run.name,difficulty: run.difficulty,runs: [i],length: run.length))
            }
            owner[i] = known[key]!
        }
        groups = list
        file = URL.applicationSupportDirectory.appending(path: "dameuse-\(job.resort.id)-\(job.scene.rawValue).json")
        if let data = try? Data(contentsOf: file), let save = try? JSONDecoder().decode(GroomShift.Save.self,from: data) {
            shift = GroomShift(save)
        } else {
            shift = GroomShift(scene: job.scene,machine: Groomer(place: .zero,heading: 0))
            let first = list.filter { !$0.name.isEmpty && $0.difficulty == .easy }.max { $0.length < $1.length } ?? list.max { $0.length < $1.length }!
            shift.machine = Self.start(first,plan,ground)
        }
        done = Set(list.filter { shift.progress($0.runs,plan) >= 0.95 }.map(\.id))
        sound.music = false
    }

    /// Engin en haut de la piste, tourné vers le bas.
    private static func start(_ group: Group, _ plan: GroomPlan, _ ground: GroomGround) -> Groomer {
        let run = plan.runs[group.runs.max { plan.runs[$0].length < plan.runs[$1].length }!]
        let down = ground.natural(run.line[0]) >= ground.natural(run.line[run.line.count-1])
        let spot = run.at(down ? min(20,run.length/3) : max(run.length-20,run.length*2/3))
        let way = down ? spot.way : -spot.way
        return Groomer(place: spot.point,heading: atan2(way.x,-way.y))
    }

    func join(_ group: Group) {
        shift.machine = Self.start(group,plan,ground)
        shift.machine.tiller = tiller
        lever = 0; steer = 0
        stage.jump()
    }

    func restart() {
        try? FileManager.default.removeItem(at: file)
        let machine = Groomer(place: shift.machine.place,heading: shift.machine.heading)
        shift = GroomShift(scene: shift.scene,machine: machine)
        done = []
        stage.clear()
    }

    func progress(_ group: Group) -> Double { shift.progress(group.runs,plan) }
    var total: Double { shift.progress(Array(plan.runs.indices),plan) }
    var place: CLLocationCoordinate2D {
        let c = plan.coordinate(shift.machine.place)
        return .init(latitude: c.lat,longitude: c.lon)
    }
    func nearest(_ c: CLLocationCoordinate2D) -> Group? {
        let p = SIMD2(Float((c.longitude-plan.longitude)*plan.scale),Float((plan.latitude-c.latitude)*110540))
        let best = plan.runs.indices.min { a,b in away(a,p) < away(b,p) }
        return best.flatMap { away($0,p) < 220 ? groups[owner[$0]] : nil }
    }
    private func away(_ r: Int,_ p: SIMD2<Float>) -> Float { plan.runs[r].line.reduce(.infinity) { min($0,simd_distance($1,p)) } }

    func save() {
        guard shift.travelled > 5, let data = try? JSONEncoder().encode(shift.save) else { return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory,withIntermediateDirectories: true)
        try? data.write(to: file,options: .atomic)
    }

    func run() async {
        #if DEBUG
        auto = UserDefaults.standard.bool(forKey: "demo") && UserDefaults.standard.bool(forKey: "previewPlaying")
        // Essais : repartir de zéro sur la piste nommée par -previewRun.
        if UserDefaults.standard.bool(forKey: "demo") {
            restart()
            if let name = UserDefaults.standard.string(forKey: "previewRun"), let group = groups.first(where: { $0.name == name }) { join(group) }
        }
        #endif
        defer { sound.stop(); save() }
        var last: CFTimeInterval?
        for await now in SkiClock.ticks() {
            if Task.isCancelled { break }
            let dt = min(0.1,now-(last ?? now))
            last = now
            guard !paused else { if ready { stage.view.isPlaying = false }; continue }
            stage.view.isPlaying = true
            advance(dt)
        }
    }

    private func advance(_ dt: Double) {
        if stage.ready != ready { ready = stage.ready; if ready && audible { sound.start() } }
        #if DEBUG
        if auto { pilot() }
        #endif
        shift.machine.lever = ready ? lever : 0
        shift.machine.steer = steer
        shift.update(dt,ground: ground,obstacles: stage.obstacles.filter { simd_distance([$0.x,$0.y],shift.machine.place) < $0.z+12 })
        stage.update(&shift,dt: Float(dt))
        let m = shift.machine
        if m.hit { sound.land(0.8) }
        sound.drive(rpm: 0.28+0.72*Double(max(abs(m.lever),abs(m.speed)/9)),strain: Double(min(1,max(0,m.grade)*1.4+(m.working ? 0.35 : 0))),
                    work: m.working ? 0.3 : 0)
        clock += dt; saved += dt; beep += dt; cheer = max(0,cheer-dt)
        if m.speed < -0.3, beep > 0.9 { beep = 0; sound.chime(1180) }
        if cheer == 0, finished != nil { finished = nil }
        if saved > 20 { saved = 0; save() }
        guard clock > 0.2 else { return }
        clock = 0
        var next = Board(kmh: Int((abs(m.speed)*3.6).rounded()),grade: Int((abs(m.grade)*100).rounded()),hectares: shift.groomed/10000)
        let near = plan.nearest(m.comb).flatMap { $0.distance < plan.runs[$0.run].half+4 ? $0 : nil }
        if let near {
            let group = groups[owner[near.run]]
            next.piste = group.id
            next.share = progress(group)
            if next.share >= 0.95, done.insert(group.id).inserted {
                finished = group.name.isEmpty ? String(localized: "Piste terminée !") : String(localized: "\(group.name) est prête !")
                cheer = 4
                sound.chime(1320)
            }
        }
        next.notice = m.slipping ? .slipping : m.working && m.quality < 0.85 ? .fast : near == nil && m.working ? .outside : nil
        if next != board { board = next }
    }

    #if DEBUG
    private func pilot() {
        let m = shift.machine
        lever = 0.7
        guard let near = plan.nearest(m.place) else { return }
        let run = plan.runs[near.run], way = run.at(near.along).way, sign: Float = simd_dot(way,m.way) >= 0 ? 1 : -1
        let goal = run.at(max(0,min(run.length,near.along+sign*14))).point-m.place
        let turn = atan2(simd_dot(goal,m.right),simd_dot(goal,m.way))
        steer = max(-1,min(1,turn*2.2))
    }
    #endif
}

private struct GroomCanvas: UIViewRepresentable {
    let stage: GroomStage
    func makeUIView(context: Context) -> SCNView { stage.view }
    func updateUIView(_ view: SCNView, context: Context) {}
}

struct GroomView: View {
    let job: GroomJob
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var session: GroomSession?
    @State private var failed = false
    @State private var choosing = false
    @State private var restarting = false
    @State private var picked: GroomSession.Group?
    @AppStorage("game.sound") private var audible = true

    var body: some View {
        ZStack {
            Alpine.ink.ignoresSafeArea()
            if let session {
                GroomCanvas(stage: session.stage).ignoresSafeArea()
                if !session.ready { ProgressView("Préparation de la dameuse").tint(.white).padding(20).background(Alpine.ink.opacity(0.8),in: .rect(cornerRadius: 18)) }
                panel(session)
            } else if failed {
                VStack(spacing: 14) { Text("Pas de piste à damer ici."); Button("Fermer") { dismiss() }.buttonStyle(.borderedProminent) }
            } else { ProgressView().tint(.white) }
        }
        .foregroundStyle(.white)
        .task {
            await Task.yield()
            guard let made = GroomSession(job) else { failed = true; return }
            made.audible = audible
            session = made
            UIApplication.shared.isIdleTimerDisabled = true
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            await made.run()
        }
        .onChange(of: phase) { session?.paused = phase != .active || choosing; if phase != .active { session?.save() } }
        .onChange(of: choosing) { session?.paused = choosing }
        .onChange(of: audible) { session?.audible = audible }
        .sheet(isPresented: $choosing) { if let session { chooser(session) } }
        .defersSystemGestures(on: .all).persistentSystemOverlays(.hidden).statusBarHidden()
    }

    private func panel(_ s: GroomSession) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 2) {
                Button("Fermer",systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).frame(width: 44,height: 44)
                Spacer()
                Label(job.resort.name,systemImage: job.scene.symbol).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                Menu {
                    Toggle("Son",systemImage: "speaker.wave.2.fill",isOn: $audible)
                    Button("Recommencer le domaine",systemImage: "arrow.counterclockwise",role: .destructive) { restarting = true }
                } label: { Label("Réglages du jeu",systemImage: "slider.horizontal.3").labelStyle(.iconOnly).frame(width: 44,height: 44) }
                Button("Plan",systemImage: "map.fill") { choosing = true }.labelStyle(.iconOnly).frame(width: 44,height: 44)
            }.padding(.horizontal,6)
                .background(LinearGradient(colors: [Alpine.ink.opacity(0.72),.clear],startPoint: .top,endPoint: .bottom).ignoresSafeArea(edges: [.top,.horizontal]))
            progress(s).padding(.horizontal,12)
            if let text = s.finished {
                Label(text,systemImage: "checkmark.seal.fill").font(.headline.weight(.heavy)).foregroundStyle(Alpine.ink)
                    .padding(.horizontal,16).padding(.vertical,10).background(Alpine.lime,in: .capsule)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else if let notice = s.board.notice { warning(notice) }
            Spacer()
            HStack(alignment: .bottom) {
                GroomWheel { s.steer = $0 }.frame(width: 172,height: 96)
                Spacer(minLength: 6)
                VStack(spacing: 8) {
                    VStack(spacing: 2) {
                        Text(verbatim: "\(s.board.kmh) km/h").font(.subheadline.weight(.heavy)).monospacedDigit()
                        Text(verbatim: "\(s.board.grade) %").font(.footnote.bold()).monospacedDigit().opacity(0.85)
                    }.lineLimit(1).fixedSize().padding(.horizontal,8).padding(.vertical,6).background(Alpine.ink.opacity(0.6),in: .rect(cornerRadius: 12))
                    Button { s.tiller.toggle() } label: {
                        VStack(spacing: 3) {
                            Image(systemName: s.tiller ? "arrow.down.to.line" : "arrow.up.to.line").font(.title3.bold())
                            Text("Fraise").font(.caption2.bold())
                        }.frame(width: 66,height: 54)
                            .foregroundStyle(s.tiller ? Alpine.ink : .white)
                            .background(s.tiller ? Alpine.lime : Alpine.ink.opacity(0.6),in: .rect(cornerRadius: 16))
                    }.accessibilityValue(s.tiller ? Text("Abaissée") : Text("Relevée"))
                }.padding(6)
                GroomLever(value: Binding { s.lever } set: { s.lever = $0 }).frame(width: 74,height: 190)
            }.padding(.horizontal,14).padding(.bottom,12)
        }
        .animation(.spring(duration: 0.3),value: s.finished)
        .sensoryFeedback(.success,trigger: s.finished) { _,new in new != nil }
        .confirmationDialog("Recommencer le domaine ?",isPresented: $restarting,titleVisibility: .visible) {
            Button("Recommencer",role: .destructive) { s.restart() }
        } message: { Text("Toute la neige damée ici redevient intacte.") }
    }

    private func progress(_ s: GroomSession) -> some View {
        HStack(spacing: 10) {
            if let id = s.board.piste {
                let group = s.groups[id]
                Circle().fill(Color(uiColor: group.difficulty.pisteInk)).stroke(.white.opacity(0.7)).frame(width: 13,height: 13)
                Text(group.name.isEmpty ? String(localized: "Piste sans nom") : group.name).font(.subheadline.bold()).lineLimit(1)
                ProgressView(value: min(1,s.board.share)).tint(Alpine.lime).frame(minWidth: 50)
                Text(s.board.share,format: .percent.precision(.fractionLength(0))).font(.subheadline.weight(.heavy)).monospacedDigit()
            } else {
                Text("Hors piste").font(.subheadline.bold())
                Spacer()
            }
            Text(verbatim: "\(s.board.hectares.formatted(.number.precision(.fractionLength(2)))) ha").font(.subheadline).monospacedDigit().opacity(0.85)
        }.padding(.horizontal,14).frame(minHeight: 40).background(Alpine.ink.opacity(0.66),in: .capsule)
    }

    private func warning(_ notice: GroomSession.Notice) -> some View {
        let text = switch notice {
        case .fast: String(localized: "Trop vite : la neige reste grossière")
        case .slipping: String(localized: "Trop raide : les chenilles patinent")
        case .outside: String(localized: "Hors piste : rien ne compte ici")
        }
        return Text(text).font(.footnote.bold()).foregroundStyle(.orange)
            .padding(.horizontal,12).padding(.vertical,6).background(Alpine.ink.opacity(0.72),in: .capsule)
    }

    private func chooser(_ s: GroomSession) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                PisteMapView(map: job.map,mapID: job.resort.id,showsUser: false,snow: true,highlight: picked.flatMap { longest($0) },
                             frameSelection: 0) { at,_ in picked = s.nearest(at) }
                    .frame(minHeight: 260)
                List {
                    if let picked {
                        Section("Sélection") { row(s,picked) }
                    }
                    Section {
                        ForEach(s.groups.filter { !$0.name.isEmpty }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { row(s,$0) }
                    } header: {
                        HStack { Text("Pistes"); Spacer(); Text(s.total,format: .percent.precision(.fractionLength(1))) }
                    }
                }.snowBackground()
            }
            .navigationTitle("Rejoindre une piste").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fermer") { choosing = false } }
        }
    }

    private func longest(_ group: GroomSession.Group) -> Piste? {
        job.map.runs.filter { $0.n.trimmingCharacters(in: .whitespacesAndNewlines) == group.name && Difficulty($0.d) == group.difficulty }.max { $0.c.count < $1.c.count }
    }

    private func row(_ s: GroomSession, _ group: GroomSession.Group) -> some View {
        Button { s.join(group); picked = nil; choosing = false } label: {
            HStack {
                Circle().fill(Color(group.difficulty.color)).frame(width: 12,height: 12)
                VStack(alignment: .leading) {
                    Text(group.name.isEmpty ? String(localized: "Piste sans nom") : group.name).font(.headline)
                    Text(verbatim: "\(Format.meters(Double(group.length))) m").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Text(s.progress(group),format: .percent.precision(.fractionLength(0))).font(.subheadline.bold()).monospacedDigit()
                Image(systemName: "arrow.right.circle.fill").font(.title2).foregroundStyle(Theme.accent)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// Direction : glisser le pouce à gauche ou à droite, relâcher pour redresser.
private struct GroomWheel: View {
    let changed: (Float) -> Void
    @State private var value: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let reach = geo.size.width/2-34
            ZStack {
                Capsule().fill(Alpine.ink.opacity(0.55)).overlay(Capsule().stroke(.white.opacity(0.25)))
                HStack { Image(systemName: "chevron.left"); Spacer(); Image(systemName: "chevron.right") }.font(.title3.bold()).opacity(0.7).padding(.horizontal,16)
                Circle().fill(Alpine.lime).frame(width: 62,height: 62)
                    .overlay(Image(systemName: "arrow.left.and.right").font(.headline.bold()).foregroundStyle(Alpine.ink)).offset(x: value*reach)
            }.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    value = max(-1,min(1,(g.location.x-geo.size.width/2)/reach))
                    changed(Float(value))
                }.onEnded { _ in
                    withAnimation(.spring(duration: 0.2)) { value = 0 }
                    changed(0)
                })
        }
        .accessibilityElement().accessibilityLabel("Direction")
        .accessibilityAdjustableAction { way in
            value = max(-1,min(1,value+(way == .increment ? 0.25 : -0.25))); changed(Float(value))
        }
    }
}

/// Levier d'avance : il reste où on le laisse, avec un cran au point mort.
private struct GroomLever: View {
    @Binding var value: Float

    var body: some View {
        GeometryReader { geo in
            let knob: CGFloat = 58, zero = geo.size.height*0.68
            let up = zero-knob/2-6, down = geo.size.height-zero-knob/2-6
            ZStack(alignment: .top) {
                Capsule().fill(Alpine.ink.opacity(0.55)).overlay(Capsule().stroke(.white.opacity(0.25)))
                Rectangle().fill(.white.opacity(0.5)).frame(width: 34,height: 2).offset(y: zero)
                Image(systemName: "chevron.up").font(.headline.bold()).opacity(0.7).offset(y: 10)
                Circle().fill(value < 0 ? .orange : Alpine.lime).frame(width: knob,height: knob)
                    .overlay(Text(verbatim: value < 0 ? String(localized: "AR") : value == 0 ? "0" : String(localized: "AV")).font(.headline.weight(.heavy)).foregroundStyle(Alpine.ink))
                    .offset(y: zero-knob/2-CGFloat(value)*(value > 0 ? up : down))
            }.frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    let d = zero-g.location.y
                    let v = Float(d > 0 ? min(1,d/up) : max(-1,d/max(1,down)))
                    value = abs(v) < 0.12 ? 0 : v
                })
        }
        .sensoryFeedback(.selection,trigger: value == 0)
        .accessibilityElement().accessibilityLabel("Avance").accessibilityValue(Text(verbatim: "\(Int(value*100)) %"))
        .accessibilityAdjustableAction { way in value = max(-1,min(1,value+(way == .increment ? 0.25 : -0.25))) }
    }
}
