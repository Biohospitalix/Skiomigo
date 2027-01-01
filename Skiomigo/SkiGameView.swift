import CoreMotion
import QuartzCore
import SwiftUI

/// Cadence de l'écran, limitée à 60 images/s.
@MainActor final class SkiClock: NSObject {
    private var link: CADisplayLink?
    private let yield: (CFTimeInterval) -> Void

    private init(_ yield: @escaping (CFTimeInterval) -> Void) { self.yield = yield }

    private var ticks = 0
    private var rate = 0

    @objc private func tick(_ link: CADisplayLink) {
        ticks += 1
        if ticks.isMultiple(of: 60) { pace(link) }
        yield(link.targetTimestamp)
    }

    /// 30 images/s quand l'appareil chauffe ou économise sa batterie. La
    /// simulation garde le même pas : ni la physique ni le chrono ne changent.
    private func pace(_ link: CADisplayLink) {
        let next = Self.framesPerSecond
        guard next != rate else { return }
        rate = next
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30,maximum: Float(next),preferred: Float(next))
    }

    static var framesPerSecond: Int {
        #if DEBUG
        if UserDefaults.standard.integer(forKey: "previewRate") == 30 { return 30 }
        #endif
        let info = ProcessInfo.processInfo
        return info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical ? 30 : 60
    }

    static func ticks() -> AsyncStream<CFTimeInterval> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { output in
            let clock = SkiClock { output.yield($0) }
            let link = CADisplayLink(target: clock,selector: #selector(tick))
            clock.pace(link)
            link.add(to: .main,forMode: .common)
            clock.link = link
            output.onTermination = { _ in Task { @MainActor in clock.link?.invalidate() } }
        }
    }
}

/// Lecture du capteur, seulement pendant une partie. Rien n'est enregistré.
@MainActor final class SkiMotion {
    private let manager = CMMotionManager()
    private var tilt = SkiTilt()
    private var last: TimeInterval?
    private var settling = true
    static let available = CMMotionManager().isDeviceMotionAvailable

    func start() {
        settling = true
        guard !manager.isDeviceMotionActive else { return }
        tilt = SkiTilt()
        last = nil
        manager.deviceMotionUpdateInterval = 1.0/100
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion,_ in
            MainActor.assumeIsolated {
                guard let self, let motion else { return }
                let g = motion.gravity
                self.tilt.read(SkiTilt.roll(g.x,g.y,g.z),dt: motion.timestamp-(self.last ?? motion.timestamp))
                self.last = motion.timestamp
                if self.settling { self.tilt.settle() }
            }
        }
    }

    func stop() { manager.stopDeviceMotionUpdates() }

    /// La tenue pendant le compte à rebours devient la position neutre.
    func calibrate() { settling = false; tilt.calibrate() }

    var roll: Double? { tilt.value }
}

/// Commandes d'une partie. Hors de l'état SwiftUI : un contact est lu par le
/// moteur à l'image suivante, sans attendre une mise à jour de l'interface.
@MainActor private final class SkiInput {
    var controls = SkiControls()
    #if DEBUG
    // Mesure du délai entre le doigt et les skis : -previewTrace YES.
    private let tracing = UserDefaults.standard.bool(forKey: "previewTrace")
    private var rows = [String]()
    func note(_ kind: String, _ values: Double...) {
        guard tracing else { return }
        rows.append(kind+","+values.map { String(format: "%.4f",$0) }.joined(separator: ","))
    }
    func save() {
        guard tracing, !rows.isEmpty else { return }
        try? rows.joined(separator: "\n").write(to: .documentsDirectory.appending(path: "trace.csv"),atomically: true,encoding: .utf8)
    }
    #endif
}

struct SkiGameView: View {
    let day: SkiGameDay
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @Environment(PisteStore.self) private var pistes
    @State private var index: Int
    @State private var round = SkiRound()
    @State private var difficulty: Difficulty = .other
    @State private var title = ""
    @State private var world: SkiWorld?
    @State private var ready = false
    @State private var best = 0.0
    @State private var personalBest = false
    @AppStorage("game.sky") private var sky = SkiSky.clear
    @AppStorage("game.sound") private var audible = true
    @AppStorage("game.music") private var music = true
    @State private var overview = false
    @State private var inset: InsetMap?
    // Plan du domaine, autour du tracé.
    private struct Domain { let id: String, map: ResortMap }
    @State private var domain: Domain?
    @State private var ghost: SkiGhost?
    @State private var reference = (time: 0.0,points: 0)
    @AppStorage("game.avatar") private var avatar = SkiStyle.alpine
    @AppStorage("game.goal") private var goal = SkiGoal.time
    @AppStorage("game.event") private var event = SkiEvent.giant
    @AppStorage("game.snow") private var snow = SkiSnow.groomed
    // Nouvelle clé : les commandes ont changé, repartir du mode conseillé.
    @AppStorage("game.controls") private var mode = SkiControls.Mode.arrows
    @AppStorage("game.training") private var training = false
    private var steeringMode: SkiControls.Mode {
        mode == .tilt && !SkiMotion.available ? .arrows : mode
    }
    // Prise en main : proposée à la première descente, puis dans les réglages.
    @AppStorage("game.lesson") private var learned = false
    @State private var lesson: SkiLesson?
    // Les commandes s'affichent une fois avant la toute première descente.
    @AppStorage("game.guided") private var guided = false
    @State private var guide = false
    @State private var input = SkiInput()
    // Redessiner les commandes quand un doigt se pose avant le départ.
    @State private var contacts = 0
    @State private var staged: SkiCourse?
    @AppStorage("game.steering") private var sensitivity = SkiControls.Sensitivity.normal
    @State private var motion = SkiMotion()
    @State private var arcade = false

    private struct Load: Equatable { let index: Int, event: SkiEvent, snow: SkiSnow }
    private var course: SkiCourse { staged ?? day.runs[index] }
    /// Neige demandée si la piste s'y prête.
    private var surface: SkiSnow {
        guard !day.runs.isEmpty else { return .groomed }
        let list = day.runs[index].snows
        return list.contains(snow) ? snow : list[0]
    }
    private var chosen: SkiEvent { day.runs.isEmpty || surface != .groomed ? .free : day.runs[index].best(event) }
    @State private var countdown: Int?
    @State private var sound = SkiSound()

    private struct Setup: Equatable {
        let index: Int, event: SkiEvent, snow: SkiSnow, avatar: SkiStyle, goal: SkiGoal, ready: Bool, training: Bool, arcade: Bool
    }

    // Sans tremplin, seule la course au temps est proposée.
    private var jumping: Bool { goal == .jumps && !day.runs.isEmpty && course.jumps > 0 }

    private func fresh() -> SkiRound {
        var next = SkiRound()
        next.avatar = avatar
        next.event = day.runs.isEmpty ? .free : chosen
        next.training = training || lesson != nil
        next.arcade = steeringMode == .lanes
        return next
    }

    init(day: SkiGameDay) {
        self.day = day
        _index = State(initialValue: day.latest ? max(0, day.runs.count-1) : 0)
    }

    var body: some View {
        GeometryReader { geo in
            if day.runs.isEmpty {
                VStack { Button("Fermer") { dismiss() }; Text("Tracé GPS insuffisant") }
            } else {
                race(course, size:geo.size)
                .onChange(of: geo.size) { if round.playing { pause() } }
                .sensoryFeedback(trigger: round.passed) { old, new in
                    guard new > old, course.event != .free else { return nil }
                    return round.lastHit == true ? .impact(weight:.light) : .error
                }
                .sensoryFeedback(.impact(weight:.heavy),trigger: round.load > 1.45) { _,new in new }
                .sensoryFeedback(.error,trigger: round.falls) { old,new in new > old }
                .onChange(of: round.falls) { old,new in if new > old { sound.crash() } }
                .onChange(of: round.bumped) { if round.bumped != nil { sound.crash() } }
                .onChange(of: round.jumps) { old,new in if new > old { sound.land(round.impact) } }
                .onChange(of: round.passed) { old,new in
                    if new > old && round.playing && course.event != .free { sound.chime(round.lastHit == true ? 1180 : 196) }
                }
            }
        }
        .background(Alpine.ink.ignoresSafeArea()).foregroundStyle(.white).tint(.white)
        .onChange(of: scene) { if scene != .active { pause() } }
        .onChange(of: audible) { if !audible { sound.stop() } else if round.playing { sound.start() } }
        .onChange(of: music,initial: true) { sound.music = music }
        .onDisappear { sound.stop() }
        .sheet(isPresented: $guide) { guideSheet }
        .sheet(isPresented: $overview) {
            NavigationStack {
                let route = course
                PisteMapView(map: domain?.map, mapID: domain?.id ?? "", track: route.track, showsUser: false, threeD: true, snow: true)
                    .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Fermer") { overview = false } }
            }
        }
        .task(id: Load(index:index,event:chosen,snow:surface)) {
            guard !day.runs.isEmpty else { return }
            ready = false
            world = nil
            countdown = nil
            round = fresh()
            let course = day.runs[index].staged(chosen,snow: surface)
            staged = course
            inset = nil
            let p = course.middle
            let match = course.name == nil ? pistes.piste(for: course.track[...]) : nil
            difficulty = match.map { Difficulty($0.d) } ?? course.difficulty
            title = course.name ?? match?.n ?? pistes.nameAtStop(lat: p.lat, lon: p.lon) ?? ""
            let resort = pistes.resort(at: .init(latitude: p.lat, longitude: p.lon))
            let plan = resort.map { pistes.map(for: $0) }
            domain = resort.flatMap { r in plan.map { Domain(id: r.id,map: $0) } }
            let lifts = plan?.lifts ?? [], ink = difficulty
            let drawing = Task.detached(priority: .userInitiated) { InsetMap(course,map: plan,difficulty: ink) }
            let marking = (title,difficulty)
            let began = Date.now
            let job = Task.detached(priority: .userInitiated) { SkiWorld(course: course, lifts: lifts, facts: (try? await LiftFacts.load()) ?? [:], marking: marking) }
            let scene = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
            #if DEBUG
            print("Décor",Date.now.timeIntervalSince(began),"s,",scene?.triangles ?? 0,"triangles")
            #endif
            let drawn = await drawing.value
            if !Task.isCancelled {
                inset = drawn
                world = scene
                ready = true
                #if DEBUG
                let quiet = UserDefaults.standard.bool(forKey: "demo")
                if UserDefaults.standard.bool(forKey: "previewGuide") { guide = true }
                if UserDefaults.standard.bool(forKey: "previewMap") { overview = true }
                #else
                let quiet = false
                #endif
                if !guided && !quiet { guided = true; guide = true }
                #if DEBUG
                if UserDefaults.standard.bool(forKey: "demo"), UserDefaults.standard.bool(forKey: "previewPlaying") {
                    let start = UserDefaults.standard.string(forKey: "previewProgress").flatMap(Double.init) ?? 0.43
                    round.distance = course.length*min(0.95,max(0,start))
                    round.passed = course.gates.filter { $0.distance < round.distance }.count
                    round.score = round.passed
                    if round.passed < course.gates.count {
                        round.lane = course.gates[round.passed].offset
                    }
                    round.playing = true
                }
                #endif
            }
        }
        .task(id: Setup(index:index,event:course.event,snow:course.snow,avatar:avatar,goal:goal,ready:ready,training:training,arcade:steeringMode == .lanes)) {
            guard !day.runs.isEmpty, ready else { return }
            if !round.playing {
                if round.distance == 0 { round = fresh() }
                loadRecord()
            }
            reference = (0,0)
            let course = course, style = avatar
            let job = Task.detached(priority: .utility) { SkiMedal.reference(for: course,style: style) }
            let result = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
            if !Task.isCancelled { reference = result }
        }
        .sheet(isPresented: $arcade) {
            SkiArcade(run: course.recordKey,title: title,event: course.event,length: Int(course.length.rounded(.up)),
                      jumps: jumping,style: round.avatar,
                      score: round.distance >= course.length ? (jumping ? round.points : Int((round.total*1000).rounded())) : nil)
        }
        .task(id: countdown) {
            guard let value = countdown else { return }
            if value > 0 {
                if steeringMode == .tilt { motion.start() }
                if audible { sound.start(); sound.chime(660) }
                do { try await Task.sleep(for: .milliseconds(620)) } catch { return }
                guard countdown == value else { return }
                countdown = value-1
            } else {
                if audible { sound.chime(1320) }
                if steeringMode == .tilt { motion.calibrate() }
                input.controls.rest()
                round.playing = true
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                if countdown == 0 { countdown = nil }
            }
        }
        .task(id: round.playing) {
            guard round.playing else { return }
            if audible { sound.start() }
            defer { sound.stop() }
            #if DEBUG
            let automatic = UserDefaults.standard.bool(forKey: "previewPlaying") && UserDefaults.standard.bool(forKey: "demo")
            #else
            let automatic = false
            #endif
            let course = course
            defer { if !round.playing { motion.stop() } }
            #if DEBUG
            defer { input.save() }
            #endif
            // En inclinaison, personne ne touche l'écran : il ne doit pas s'éteindre.
            UIApplication.shared.isIdleTimerDisabled = true
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            var last: CFTimeInterval?
            for await now in SkiClock.ticks() {
                guard round.playing else { break }
                guard scene == .active else { pause(); return }
                let dt = now-(last ?? now)
                last = now
                // Une seule écriture d'état par image.
                var next = round
                if automatic {
                    next.pilot(course,limit: 17)
                    #if DEBUG
                    // Vérifier les figures : -previewTrick spin ou flip.
                    if next.airborne, next.airTime > 0.05, next.airTime < 0.15, let trick = UserDefaults.standard.string(forKey:"previewTrick") {
                        if trick == "flip" { next.brake = 1 } else { next.steer = 1 }
                    } else if next.airborne { next.steer = 0; next.brake = 0 }
                    // Vérifier la chute : viser le piquet de la prochaine porte.
                    if UserDefaults.standard.bool(forKey:"previewFall"), next.passed < course.gates.count {
                        let gate = course.gates[next.passed]
                        next.steer = next.steer(toward: gate.offset+(gate.offset > 0 ? -1 : 1)*(gate.half+0.01))
                    }
                    #endif
                }
                else {
                    input.controls.sensitivity = sensitivity
                    input.controls.update(dt,roll: motion.roll,round: &next)
                    if steeringMode == .lanes { next.arcade = true }
                }
                next.advance(dt,course: course)
                round = next
                if var now = lesson {
                    now.watch(next,dt)
                    // Une descente suffit : ne pas brider les suivantes.
                    if now.finished || !next.playing, !learned { learned = true }
                    if now.finished && !round.released { round.released = true }
                    if now != lesson { lesson = now }
                }
                #if DEBUG
                input.note("image",CACurrentMediaTime(),now,next.steer,next.heading,next.lane,next.brake,next.glide,next.distance,Double(next.score),Double(next.passed),Double(next.falls))
                #endif
                // Avant toute suspension : la fin de partie annule cette tâche.
                if !next.playing && !automatic { keep(next,course: course) }
                sound.update(speed: next.glide,carve: abs(next.lateralSpeed)*0.8*next.load,brake: max(next.brake,next.skid),
                             airborne: next.airborne,fallen: next.fall != nil)
            }
        }
    }

    /// Un record par discipline, par objectif et par règle du jeu.
    private func key(_ round: SkiRound, _ course: SkiCourse) -> String {
        course.key(round.avatar,jumps: jumping)+(round.training ? ".training" : round.arcade ? ".arcade" : "")
    }

    private func keep(_ round: SkiRound, course: SkiCourse) {
        guard let time = round.finalTime(for: course) else { return }
        let key = key(round,course)
        // Le mode a pu changer pendant une pause : relire le bon record.
        best = UserDefaults.standard.double(forKey: key)
        if jumping {
            guard round.points > 0, Double(round.points) > best else { return }
            best = Double(round.points)
        } else {
            guard best == 0 || time < best else { return }
            best = time
            SkiGhost(time: time,splits: round.splits,trace: round.trace).save(key)
        }
        personalBest = true
        UserDefaults.standard.set(best,forKey: key)
    }

    private func loadRecord() {
        let key = key(fresh(),course)
        best = UserDefaults.standard.double(forKey: key)
        ghost = jumping ? nil : SkiGhost.load(key)
        personalBest = false
    }

    private func pause() {
        countdown = nil
        input.controls.reset()
        round.playing = false
        round.steer = 0
        round.brake = 0
        round.tuck = 0
    }

    private func start() {
        #if DEBUG
        let quiet = UserDefaults.standard.bool(forKey: "demo") && !UserDefaults.standard.bool(forKey: "previewLesson")
        #else
        let quiet = false
        #endif
        lesson = learned || quiet ? nil : SkiLesson(mode: steeringMode)
        restart()
    }

    private func learn() {
        lesson = SkiLesson(mode: steeringMode)
        restart()
    }

    /// Passer le tutoriel relance une vraie descente, à pleine vitesse.
    private func skip() {
        learned = true
        lesson = nil
        restart()
    }

    private func restart() {
        // Le fantôme suivant est la meilleure descente, y compris la dernière.
        loadRecord()
        input.controls.restart()
        round = fresh()
        countdown = 3
    }

    private func select(_ next: Int) {
        index = next
        lesson = nil
        round = fresh()
    }

    private var header: some View {
        HStack(spacing: 2) {
            Button("Fermer", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).frame(width: 44,height: 44)
            Spacer()
            if !day.runs.isEmpty {
                Menu {
                    ForEach(day.runs.indices, id: \.self) { i in
                        Button("Descente \(i+1)") { select(i) }
                    }
                } label: {
                    VStack {
                        if day.runs.count > 1 { Text("Descente \(index+1)/\(day.runs.count)").font(.caption) }
                        HStack(spacing:6) {
                            Circle().fill(Color(uiColor:difficulty.pisteInk)).frame(width:10,height:10)
                            Text(title).bold().lineLimit(1)
                        }
                    }
                    if !round.playing && day.runs.count > 1 { Image(systemName: "chevron.down") }
                }.disabled(round.playing || countdown != nil || day.runs.count < 2)
            }
            Spacer()
            if !day.runs.isEmpty {
                if world != nil && !round.playing {
                    Menu {
                        Picker("Météo",selection:$sky) {
                            ForEach(SkiSky.allCases,id: \.self) { mode in
                                Label(mode.title,systemImage: mode.symbol).tag(mode)
                            }
                        }
                        Button("Commandes et gestes",systemImage:"gamecontroller.fill") { guide = true }
                        Toggle("Son",systemImage:"speaker.wave.2.fill",isOn:$audible)
                        Toggle("Musique",systemImage:"music.note",isOn:$music).disabled(!audible)
                    } label: {
                        Label("Réglages du jeu",systemImage:"slider.horizontal.3").labelStyle(.iconOnly).frame(width:44,height:44)
                    }
                }
                if !round.playing {
                    Button("Relief en 3D", systemImage: "view.3d") {
                        pause()
                        overview = true
                    }.labelStyle(.iconOnly).frame(width: 44,height: 44)
                }
            }
            if round.playing {
                Button("Rejouer",systemImage:"arrow.counterclockwise") { start() }
                    .labelStyle(.iconOnly).frame(width:44,height:44)
            }
            Button("Pause", systemImage: "pause.fill") { pause() }
                .labelStyle(.iconOnly).frame(width: 44,height: 44).disabled(!round.playing)
        }.padding(.horizontal,6).frame(minHeight:46)
    }

    private func race(_ course: SkiCourse, size: CGSize) -> some View {
        let racing = round.playing || countdown != nil
        let compact = size.height < 500 || size.width < 440
        return ZStack {
            // Le décor s’étend sous les bords. Les commandes restent dans
            // la zone utilisable, y compris au changement d’écran du Duo.
            Group {
                if let world {
                    SkiScene(world:world,round:round,sky:sky,ghost:ghost,
                             showcase:round.distance == 0 && !round.playing && countdown == nil).id("\(index) \(course.event) \(course.snow)")
                } else if ready {
                    SkiSlope(course:course,round:round,difficulty:difficulty,title:title)
                } else { ProgressView() }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .ignoresSafeArea()
            // Dès le compte à rebours, pour qu’un doigt déjà posé dirige au départ.
            if racing { steering(size: size) }
            VStack(spacing:0) {
                header
                    .background(LinearGradient(colors:[Alpine.ink.opacity(0.72),Alpine.ink.opacity(0)],
                                               startPoint:.top,endPoint:.bottom).ignoresSafeArea(edges:[.top,.horizontal]))
                ProgressView(value:round.distance,total:course.length).tint(Alpine.lime)
                HStack(alignment:.top) {
                    // Les messages restent sous le chrono : rien ne couvre la piste.
                    VStack(alignment:.leading,spacing:6) {
                        RaceHUD(course:course,round:round,ghost:ghost,jumping:jumping,compact:compact)
                        if round.playing, let fall = round.fall {
                            Text(fall.straddled ? "Dans la porte !" : "Chute !").font(.headline.weight(.heavy)).foregroundStyle(.orange)
                                .padding(.horizontal,12).padding(.vertical,6).background(Alpine.ink.opacity(0.72),in:.capsule)
                                .transition(.scale(scale:0.6,anchor:.topLeading).combined(with:.opacity))
                        } else if round.playing, let bump = round.bumped, round.elapsed-bump < 1.4 {
                            Text("Piquet touché !").font(.headline.weight(.heavy)).foregroundStyle(.orange)
                                .padding(.horizontal,12).padding(.vertical,6).background(Alpine.ink.opacity(0.72),in:.capsule)
                        } else if round.playing, let landing = round.landing, round.elapsed-landing.time < 1.6 {
                            LandingBadge(landing:landing).id(landing.time)
                                .transition(.scale(scale:0.6,anchor:.topLeading).combined(with:.opacity))
                        }
                    }
                    Spacer()
                    if let inset, size.width >= 320 && size.height >= 400 {
                        CourseInset(map:inset,course:course,distance:round.distance)
                            .frame(width:InsetMap.size.width,height:InsetMap.size.height).scaleEffect(compact ? 0.84 : 1,anchor:.topTrailing)
                    }
                }.padding(compact ? 8 : 14).allowsHitTesting(false)
                    .opacity(round.distance == 0 && !round.playing && countdown == nil ? 0 : 1)
                if racing, let lesson, countdown != nil || round.playing {
                    LessonCard(lesson:lesson,mode:steeringMode) { skip() }
                        .padding(.horizontal,compact ? 8 : 14).transition(.opacity)
                }
                Spacer(minLength:0)
                if round.playing {
                    SpeedPanel(round:round,speed:round.speed(on:course)).allowsHitTesting(false)
                        .padding(.bottom,Self.padHeight+18).padding(.horizontal,compact ? 10 : 18)
                }
                if !round.playing && countdown == nil && ready {
                    controls(course).background(Alpine.ink.opacity(0.95),in:RoundedRectangle(cornerRadius:22))
                        .frame(maxWidth:510).padding(8)
                }
            }
            if let countdown {
                Text(countdown > 0 ? "\(countdown)" : String(localized:"Partez !"))
                    .font(.system(size:countdown > 0 ? 120 : 64,weight:.black,design:.rounded))
                    .foregroundStyle(countdown > 0 ? .white : Alpine.lime)
                    .shadow(color:Alpine.ink.opacity(0.7),radius:12)
                    .id(countdown).transition(.scale(scale:1.5).combined(with:.opacity))
                    .allowsHitTesting(false)
            }
        }.animation(.easeOut(duration:0.22),value:countdown)
            .animation(.spring(duration:0.3),value:round.landing)
            .animation(.spring(duration:0.3),value:round.falls)
            // Sur un iPhone à bouton principal, le bord bas ouvre le Centre de
            // contrôle et retarde les contacts. Le jeu passe en premier.
            .defersSystemGestures(on:racing ? .all : [])
            .persistentSystemOverlays(racing ? .hidden : .automatic)
    }

    private var guideSheet: some View {
        ControlsGuide(mode:$mode,sensitivity:$sensitivity,training:$training,
                      locked:round.distance > 0 && round.distance < course.length) {
            guide = false
            learn()
        }
    }

    private static let padHeight: CGFloat = 96

    /// Toute la zone sous l'en-tête reçoit les pouces. Les dessins indiquent où
    /// les poser mais n'interceptent rien.
    private func steering(size: CGSize) -> some View {
        ZStack(alignment: .bottom) {
            SkiTouches(input: input, mode: steeringMode) { contacts += 1 }
                .accessibilityLabel("Direction")
            SkiPads(controls: input.controls, mode: steeringMode, round: round, contacts: contacts)
                .frame(height: Self.padHeight)
                .padding(.horizontal, 10).padding(.bottom, 10)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sensoryFeedback(.selection, trigger: input.controls.line)
        .sensoryFeedback(.impact(weight: .medium), trigger: round.brake > 0.5) { _, braking in braking }
    }

    @ViewBuilder private var record: some View {
        if best > 0 {
            HStack {
                Label("Record",systemImage:"trophy.fill")
                Text(verbatim:jumping ? raceScore(Int(best)) : raceTime(best)).monospacedDigit()
            }.font(.subheadline.bold()).foregroundStyle(Alpine.lime)
        }
    }

    private func controls(_ course: SkiCourse) -> some View {
        let finished = round.distance >= course.length
        return ViewThatFits(in:.vertical) {
            setup(course,finished,hints:true)
            // Petit écran : garder tous les choix, laisser les explications aux gestes.
            setup(course,finished,hints:false)
            actions(course,finished)
        }.multilineTextAlignment(.center).padding(14)
    }

    private func setup(_ course: SkiCourse, _ finished: Bool, hints: Bool) -> some View {
            VStack(spacing:hints ? 10 : 8) {
                if finished {
                    FinishPanel(course:course,round:round,reference:reference,jumping:jumping,
                                personalBest:personalBest,previous:ghost?.time)
                } else if round.distance == 0 {
                    AvatarPicker(avatar:$avatar)
                    if day.runs[index].snows.count > 1 {
                        SnowPicker(snows:day.runs[index].snows,chosen:surface) { snow = $0 }
                    }
                    if surface == .groomed {
                        EventPicker(events:day.runs[index].events,chosen:chosen) { event = $0 }
                    }
                    if course.jumps > 0 {
                        Picker("Objectif",selection:$goal) {
                            Text("Chrono").tag(SkiGoal.time)
                            Text("Sauts").tag(SkiGoal.jumps)
                        }.pickerStyle(.segmented).colorScheme(.dark)
                    }
                    ModePicker(mode:$mode)
                    if hints { Label { steeringMode.faster } icon: { Image(systemName:"gauge.with.dots.needle.67percent") }
                        .font(.footnote.bold()).foregroundStyle(Alpine.lime) }
                    if training { Text("Entraînement : vitesse limitée, piquets sans chute, hors Top 10.").font(.footnote).foregroundStyle(Alpine.lime) }
                    if hints || course.snow == .moguls { Text(jumping ? String(localized:"Arrivez en schuss et faites le geste de frein sur la bosse ou le tremplin. Jouez à l’arrêt.") :
                            course.snow == .moguls ? String(localized:"Passez par les creux et tournez sur les crêtes. Trop vite tout droit, les bosses vous renvoient en l’air.") :
                            course.snow == .powder ? String(localized:"La neige profonde freine et les skis tournent moins court. Gardez de l’élan.") :
                            course.event == .free ? String(localized:"Aucune porte, choisissez votre ligne. Jouez à l’arrêt.") :
                            String(localized:"Porte manquée : 3 s. Piquet ou fanion touché : chute ! Jouez à l’arrêt.")).font(.footnote) }
                    MedalTargets(reference:reference,jumping:jumping)
                }
                record
                actions(course,finished)
            }.fixedSize(horizontal:false,vertical:true)
    }

    private func actions(_ course: SkiCourse, _ finished: Bool) -> some View {
        HStack {
            if !finished && round.distance == 0 {
                Button { guide = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: training ? "graduationcap.fill" : "gamecontroller.fill")
                        Text("Tous les gestes")
                    }.font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 12).frame(minHeight: 46).background(.white.opacity(0.14), in: .capsule)
                }
            }
            Button {
                if finished || round.distance == 0 { start() } else { countdown = 3 }
            } label: {
                Text(finished ? String(localized:"Rejouer") : round.distance > 0 ?
                     String(localized:"Reprendre") : String(localized:"Démarrer"))
                    .bold().padding(.horizontal,22).frame(minHeight:46)
                    .foregroundStyle(Alpine.ink).background(Alpine.lime,in:.capsule)
            }
            if finished && index+1 < day.runs.count {
                Button("Descente suivante") { select(index+1) }
            }
            // Pistes publiques seulement. Une trace GPS personnelle ne quitte pas l’appareil.
            if finished && course.name != nil && round.ranked {
                Button("Top 10",systemImage:"trophy.fill") { arcade = true }.bold().padding(.horizontal,8).frame(minHeight:44)
            }
            if !finished && round.distance > 0 {
                Button("Rejouer") { restart() }
            }
        }
    }
}

/// Dessin des commandes, reflet exact de ce que le moteur reçoit.
private struct SkiPads: View {
    let controls: SkiControls
    let mode: SkiControls.Mode
    let round: SkiRound
    let contacts: Int

    private func tile(_ symbol: String, active: Bool, strength: Double = 1, tint: Color = Alpine.lime) -> some View {
        Image(systemName: symbol).font(.system(size: 30, weight: .heavy))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(active ? Alpine.ink : .white)
            .background {
                RoundedRectangle(cornerRadius: 24).fill(Alpine.ink.opacity(0.42))
                if active { RoundedRectangle(cornerRadius: 24).fill(tint.opacity(0.55+0.45*min(1, strength))) }
                RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.35), lineWidth: 1.5)
            }
    }

    private func arrow(_ side: SkiControls.Side) -> some View {
        tile(side == .left ? "arrow.left" : "arrow.right",
             active: controls.holds(side), strength: abs(round.steer), tint: round.brake > 0 ? .orange : Alpine.lime)
            .frame(width: 104)
    }

    /// Le curseur montre l'angle demandé aux skis.
    private func gauge(_ width: CGFloat) -> some View {
        let travel = width/2-24
        return ZStack {
            Capsule().fill(Alpine.ink.opacity(0.42)).frame(height: 52)
            Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1.5).frame(height: 52)
            HStack { Image(systemName: "chevron.left"); Spacer(); Image(systemName: "chevron.right") }
                .font(.headline.bold()).padding(.horizontal, 14)
            Circle().fill(round.brake > 0 ? Color.orange : Alpine.lime).frame(width: 40, height: 40)
                .overlay(Image(systemName: mode == .tilt ? "iphone.gen3" : "arrow.left.and.right").font(.footnote.bold()).foregroundStyle(Alpine.ink))
                .offset(x: travel*controls.steer)
        }.frame(width: width)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            switch mode {
            case .arrows:
                arrow(.left)
                Spacer(minLength: 0)
                arrow(.right)
            case .slide, .tilt:
                Spacer(minLength: 0)
                gauge(190)
                Spacer(minLength: 0)
            case .stick:
                gauge(160)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    tile("minus", active: controls.presses(.brake), tint: .orange)
                    tile("plus", active: controls.presses(.tuck))
                }.frame(width: SkiControls.pedals-18)
            case .lanes:
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Image(systemName: "chevron.left")
                    ForEach(-1...1, id: \.self) { i in
                        Capsule().fill(i == controls.line ? (round.brake > 0 ? Color.orange : Alpine.lime) : .white.opacity(0.35))
                            .frame(width: 34, height: 10)
                    }
                    Image(systemName: "chevron.right")
                }.font(.headline.bold()).padding(.horizontal, 16).frame(height: 44)
                    .background(Alpine.ink.opacity(0.42), in: .capsule)
                Spacer(minLength: 0)
            }
        }.frame(maxHeight: .infinity, alignment: .bottom).accessibilityHidden(true)
    }
}

/// Une seule surface UIKit pour tous les modes. Chaque contact est suivi
/// séparément, sans reconnaisseur de geste qui attend, arbitre ou annule.
private struct SkiTouches: UIViewRepresentable {
    let input: SkiInput
    let mode: SkiControls.Mode
    let changed: () -> Void

    final class Surface: UIView {
        var input: SkiInput?
        var changed: (() -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
            backgroundColor = .clear
            isAccessibilityElement = true
            accessibilityTraits = .allowsDirectInteraction
        }
        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            input?.controls.width = bounds.width
            input?.controls.height = bounds.height
        }

        private func each(_ touches: Set<UITouch>, _ event: UIEvent?, _ act: (Int, CGPoint) -> Void) {
            // Un contact perdu par le système ne doit pas rester appuyé.
            if let all = event?.touches(for: self) {
                input?.controls.keep(Set((all.filter { $0.phase != .ended && $0.phase != .cancelled }.union(touches)).map(\.hash)))
            }
            for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
                act(touch.hash, touch.location(in: self))
                #if DEBUG
                input?.note("doigt", CACurrentMediaTime(), touch.timestamp, Double(touch.phase.rawValue), touch.location(in: self).x)
                #endif
            }
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            each(touches, event) { input?.controls.began($0, x: $1.x, y: $1.y) }
            changed?()
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            each(touches, event) { input?.controls.moved($0, x: $1.x, y: $1.y) }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            each(touches, event) { id, _ in input?.controls.ended(id) }
            changed?()
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            each(touches, event) { id, _ in input?.controls.cancelled(id) }
            changed?()
        }
    }

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ view: Surface, context: Context) {
        view.input = input
        view.changed = changed
        input.controls.mode = mode
        input.controls.width = view.bounds.width > 0 ? view.bounds.width : input.controls.width
    }
}
