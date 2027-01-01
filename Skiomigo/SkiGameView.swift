import CoreMotion
import QuartzCore
import SwiftUI

/// Cadence de l'écran, limitée à 60 images/s.
@MainActor private final class SkiClock: NSObject {
    private var link: CADisplayLink?
    private let yield: (CFTimeInterval) -> Void

    private init(_ yield: @escaping (CFTimeInterval) -> Void) { self.yield = yield }

    @objc private func tick(_ link: CADisplayLink) { yield(link.targetTimestamp) }

    static func ticks() -> AsyncStream<CFTimeInterval> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { output in
            let clock = SkiClock { output.yield($0) }
            let link = CADisplayLink(target: clock,selector: #selector(tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30,maximum: 60,preferred: 60)
            link.add(to: .main,forMode: .common)
            clock.link = link
            output.onTermination = { _ in Task { @MainActor in clock.link?.invalidate() } }
        }
    }
}

/// Lecture du capteur, seulement pendant une partie. Rien n'est enregistré.
@MainActor private final class SkiMotion {
    private let manager = CMMotionManager()
    private var smooth: Double?
    private(set) var neutral: Double?
    static let available = CMMotionManager().isDeviceMotionAvailable

    func start() {
        guard !manager.isDeviceMotionActive else { return }
        smooth = nil
        manager.deviceMotionUpdateInterval = 1.0/60
        manager.startDeviceMotionUpdates()
    }

    func stop() { manager.stopDeviceMotionUpdates(); neutral = nil }

    private func angle() -> Double? {
        guard let g = manager.deviceMotion?.gravity else { return nil }
        let now = SkiTilt.angle(g.x,g.y,g.z)
        smooth = smooth.map { $0+(now-$0)*0.3 } ?? now
        return smooth
    }

    /// La tenue de l'appareil au départ devient la position neutre.
    func calibrate() { neutral = angle().flatMap { $0 <= SkiTilt.flattest ? $0 : nil } }

    var controls: (tuck: Double, brake: Double)? {
        guard let neutral, let angle = angle() else { return nil }
        return SkiTilt.controls(angle,neutral: neutral)
    }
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
    @State private var ghost: SkiGhost?
    @State private var reference = (time: 0.0,points: 0)
    @AppStorage("game.avatar") private var avatar = SkiStyle.alpine
    @AppStorage("game.goal") private var goal = SkiGoal.time
    @AppStorage("game.event") private var event = SkiEvent.giant
    @AppStorage("game.tilt") private var tilt = true
    @State private var staged: SkiCourse?
    @State private var motion = SkiMotion()
    @State private var leaning = false
    @State private var arcade = false

    private struct Load: Equatable { let index: Int, event: SkiEvent }
    private var course: SkiCourse { staged ?? day.runs[index] }
    private var chosen: SkiEvent { day.runs.isEmpty ? .free : day.runs[index].best(event) }
    private var tilting: Bool { tilt && SkiMotion.available }
    @State private var countdown: Int?
    @State private var sound = SkiSound()

    private struct Setup: Equatable {
        let index: Int, event: SkiEvent, avatar: SkiStyle, goal: SkiGoal, ready: Bool
    }

    // Sans tremplin, seule la course au temps est proposée.
    private var jumping: Bool { goal == .jumps && !day.runs.isEmpty && course.jumps > 0 }

    private func fresh() -> SkiRound {
        var next = SkiRound()
        next.avatar = avatar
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
                .onChange(of: geo.size) { round.brake = 0; round.tuck = 0 }
                .sensoryFeedback(trigger: round.passed) { old, new in
                    guard new > old, course.event != .free else { return nil }
                    return round.lastHit == true ? .impact(weight:.light) : .error
                }
                .sensoryFeedback(.impact(weight:.heavy),trigger: round.load > 1.45) { _,new in new }
                .sensoryFeedback(.error,trigger: round.falls) { old,new in new > old }
                .onChange(of: round.falls) { old,new in if new > old { sound.crash() } }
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
        .sheet(isPresented: $overview) {
            NavigationStack {
                let route = course
                PisteMapView(track: route.track, showsUser: false, threeD: true, snow: true)
                    .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Fermer") { overview = false } }
            }
        }
        .task(id: Load(index:index,event:chosen)) {
            guard !day.runs.isEmpty else { return }
            ready = false
            world = nil
            countdown = nil
            round = fresh()
            let course = day.runs[index].staged(chosen)
            staged = course
            inset = InsetMap(course)
            let p = course.middle
            let match = course.name == nil ? pistes.piste(for: course.track[...]) : nil
            difficulty = match.map { Difficulty($0.d) } ?? course.difficulty
            title = course.name ?? match?.n ?? pistes.nameAtStop(lat: p.lat, lon: p.lon) ?? ""
            let resort = pistes.resort(at: .init(latitude: p.lat, longitude: p.lon))
            let lifts = resort.map { pistes.map(for: $0).lifts } ?? []
            let marking = (title,difficulty)
            let began = Date.now
            let job = Task.detached(priority: .userInitiated) { SkiWorld(course: course, lifts: lifts, marking: marking) }
            let scene = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
            #if DEBUG
            print("Décor",Date.now.timeIntervalSince(began),"s,",scene?.triangles ?? 0,"triangles")
            #endif
            if !Task.isCancelled {
                world = scene
                ready = true
                #if DEBUG
                if UserDefaults.standard.bool(forKey: "demo"), UserDefaults.standard.bool(forKey: "previewPlaying") {
                    let start = UserDefaults.standard.string(forKey: "previewProgress").flatMap(Double.init) ?? 0.43
                    round.distance = course.length*min(0.95,max(0,start))
                    round.passed = course.gates.filter { $0.distance < round.distance }.count
                    round.score = round.passed
                    if round.passed < course.gates.count {
                        round.target = course.gates[round.passed].offset
                        round.lane = round.target
                    }
                    round.playing = true
                }
                #endif
            }
        }
        .task(id: Setup(index:index,event:course.event,avatar:avatar,goal:goal,ready:ready)) {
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
                if tilting { motion.start() }
                if audible { sound.start(); sound.chime(660) }
                do { try await Task.sleep(for: .milliseconds(620)) } catch { return }
                guard countdown == value else { return }
                countdown = value-1
            } else {
                if audible { sound.chime(1320) }
                if tilting { motion.calibrate() }
                leaning = motion.neutral != nil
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
            defer { if !round.playing { motion.stop(); leaning = false } }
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
                    // Vérifier la chute : viser le piquet de la prochaine porte.
                    if UserDefaults.standard.bool(forKey:"previewFall"), next.passed < course.gates.count {
                        let gate = course.gates[next.passed]
                        next.target = gate.offset+(gate.offset > 0 ? -1 : 1)*(gate.half+0.01)
                    }
                    #endif
                }
                else if let lean = motion.controls { next.tuck = lean.tuck; next.brake = lean.brake }
                next.advance(dt,course: course)
                round = next
                // Avant toute suspension : la fin de partie annule cette tâche.
                if !next.playing && !automatic { keep(next,course: course) }
                sound.update(speed: next.glide,carve: abs(next.lateralSpeed)*0.8*next.load,brake: next.brake,
                             airborne: next.airborne,fallen: next.fall != nil)
            }
        }
    }

    private func keep(_ round: SkiRound, course: SkiCourse) {
        guard let time = round.finalTime(for: course) else { return }
        let key = course.key(round.avatar,jumps: jumping)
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
        let key = course.key(avatar,jumps: jumping)
        best = UserDefaults.standard.double(forKey: key)
        ghost = jumping ? nil : SkiGhost.load(key)
        personalBest = false
    }

    private func pause() {
        countdown = nil
        round.playing = false
        round.brake = 0
        round.tuck = 0
    }

    private func restart() {
        // Le fantôme suivant est la meilleure descente, y compris la dernière.
        loadRecord()
        round = fresh()
        countdown = 3
    }

    private func select(_ next: Int) {
        index = next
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
                        if SkiMotion.available {
                            Toggle("Incliner pour accélérer et freiner",systemImage:"iphone.gen3.radiowaves.left.and.right",isOn:$tilt)
                        }
                        Toggle("Son",systemImage:"speaker.wave.2.fill",isOn:$audible)
                        Toggle("Musique",systemImage:"music.note",isOn:$music).disabled(!audible)
                    } label: {
                        Label("Météo",systemImage:sky.symbol).labelStyle(.iconOnly).frame(width:44,height:44)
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
                Button("Rejouer",systemImage:"arrow.counterclockwise") { restart() }
                    .labelStyle(.iconOnly).frame(width:44,height:44)
            }
            Button("Pause", systemImage: "pause.fill") { pause() }
                .labelStyle(.iconOnly).frame(width: 44,height: 44).disabled(!round.playing)
        }.padding(.horizontal,6).frame(minHeight:46)
    }

    private func race(_ course: SkiCourse, size: CGSize) -> some View {
        let compact = size.height < 500 || size.width < 440
        return ZStack {
            // Le décor s’étend sous les bords. Les commandes restent dans
            // la zone utilisable, y compris au changement d’écran du Duo.
            Group {
                if let world {
                    SkiScene(world:world,round:round,sky:sky,ghost:ghost,
                             showcase:round.distance == 0 && !round.playing && countdown == nil).id("\(index) \(course.event)")
                } else if ready {
                    SkiSlope(course:course,round:round,difficulty:difficulty,title:title)
                } else { ProgressView() }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .ignoresSafeArea()
            // Dès le compte à rebours, pour qu’un doigt déjà posé dirige au départ.
            if round.playing || countdown != nil {
                steering(course,width:size.width)
            }
            VStack(spacing:0) {
                header
                    .background(LinearGradient(colors:[Alpine.ink.opacity(0.72),Alpine.ink.opacity(0)],
                                               startPoint:.top,endPoint:.bottom).ignoresSafeArea(edges:.top))
                ProgressView(value:round.distance,total:course.length).tint(Alpine.lime)
                HStack(alignment:.top) {
                    RaceHUD(course:course,round:round,ghost:ghost,jumping:jumping,compact:compact)
                    Spacer()
                    if let inset, size.width >= 320 && size.height >= 400 {
                        CourseInset(map:inset,course:course,distance:round.distance)
                            .frame(width:84,height:110).scaleEffect(compact ? 0.78 : 1,anchor:.topTrailing)
                    }
                }.padding(compact ? 8 : 14).allowsHitTesting(false)
                    .opacity(round.distance == 0 && !round.playing && countdown == nil ? 0 : 1)
                Spacer(minLength:0)
                if round.playing, let fall = round.fall {
                    Text(fall.straddled ? "Enfourché !" : "Chute !")
                        .font(.system(size:44,weight:.black,design:.rounded)).foregroundStyle(.orange)
                        .padding(.horizontal,20).padding(.vertical,8)
                        .background(Alpine.ink.opacity(0.8),in:RoundedRectangle(cornerRadius:20))
                        .rotationEffect(.degrees(-5)).transition(.scale(scale:0.4).combined(with:.opacity)).allowsHitTesting(false)
                    Spacer(minLength:0)
                    Spacer(minLength:0)
                } else if round.playing, let landing = round.landing, round.elapsed-landing.time < 1.6 {
                    LandingBadge(landing:landing).id(landing.time)
                        .transition(.scale(scale:0.6).combined(with:.opacity)).allowsHitTesting(false)
                    Spacer(minLength:0)
                    Spacer(minLength:0)
                }
                if round.playing {
                    SpeedPanel(round:round,speed:round.speed(on:course)).allowsHitTesting(false)
                        .padding(.bottom,56).padding(.horizontal,compact ? 10 : 18)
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
    }

    private func steering(_ course: SkiCourse,width: CGFloat) -> some View {
        let half = max(1,min(250,width*0.42))
        return VStack(spacing:6) {
            Spacer(minLength:0)
            ZStack {
                Capsule().fill(Alpine.ink.opacity(0.84)).frame(width:half*2+24,height:34)
                Capsule().fill(.white.opacity(0.32)).frame(width:half*2,height:4)
                if round.passed < course.gates.count, !course.gates[round.passed].open ||
                    course.gates[round.passed].distance-round.distance < 110 {
                    let gate = course.gates[round.passed]
                    Capsule().fill(Alpine.lime).frame(width:half*2*(gate.open ? SkiCourse.Ramp.halfWidth : gate.clearance),height:9)
                        .offset(x:half*gate.offset)
                }
                Circle().fill(.white).frame(width:18,height:18)
                    .overlay(Circle().stroke(Alpine.ink,lineWidth:2)).offset(x:half*round.lane)
                // Porte suivante, en retrait, pour préparer l'enchaînement.
                if round.passed+1 < course.gates.count, course.event != .free {
                    Capsule().fill(.white.opacity(0.55)).frame(width:half*2*course.gates[round.passed+1].clearance*0.5,height:4)
                        .offset(x:half*course.gates[round.passed+1].offset)
                }
                if round.tuck > 0 {
                    Capsule().fill(Alpine.lime).frame(width:half*2*round.tuck,height:4).offset(y:-13)
                }
                if round.brake > 0 {
                    Capsule().fill(.orange).frame(width:half*2*round.brake,height:4).offset(y:13)
                }
            }.padding(.bottom,10)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0).onChanged { value in
            round.target = min(0.88,max(-0.88,(value.location.x-width/2)/half))
            guard !leaning else { return }
            round.brake = min(1,max(0,(value.translation.height-10)/60))
            round.tuck = min(1,max(0,(-value.translation.height-18)/60))
        }.onEnded { _ in if !leaning { round.brake = 0; round.tuck = 0 } })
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
            VStack(spacing:10) {
                if finished {
                    FinishPanel(course:course,round:round,reference:reference,jumping:jumping,
                                personalBest:personalBest,previous:ghost?.time)
                } else if round.distance == 0 {
                    AvatarPicker(avatar:$avatar)
                    EventPicker(events:day.runs[index].events,chosen:chosen) { event = $0 }
                    if course.jumps > 0 {
                        Picker("Objectif",selection:$goal) {
                            Text("Chrono").tag(SkiGoal.time)
                            Text("Sauts").tag(SkiGoal.jumps)
                        }.pickerStyle(.segmented).colorScheme(.dark)
                    }
                    Text(tilting ? String(localized:"Glissez pour tourner. Inclinez l’appareil vers l’avant pour accélérer, vers vous pour freiner.") :
                            String(localized:"Glissez pour tourner. Vers le bas pour freiner, vers le haut pour aller plus vite.")).font(.footnote.bold())
                    Text(jumping ? String(localized:"Groupez-vous sur le tremplin, puis relâchez avant la lèvre. Jouez à l’arrêt.") :
                            course.event == .free ? String(localized:"Aucune porte, choisissez votre ligne. Jouez à l’arrêt.") :
                            String(localized:"Porte manquée : 3 s. Piquet enfourché : chute ! Jouez à l’arrêt.")).font(.footnote)
                    MedalTargets(reference:reference,jumping:jumping)
                }
                record
                actions(course,finished)
            }.fixedSize(horizontal:false,vertical:true)
            actions(course,finished)
        }.multilineTextAlignment(.center).padding(14)
    }

    private func actions(_ course: SkiCourse, _ finished: Bool) -> some View {
        HStack {
            Button {
                if finished || round.distance == 0 { restart() } else { countdown = 3 }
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
            if finished && course.name != nil {
                Button("Top 10",systemImage:"trophy.fill") { arcade = true }.bold().padding(.horizontal,8).frame(minHeight:44)
            }
            if !finished && round.distance > 0 {
                Button("Rejouer") { restart() }
            }
        }
    }
}
