import SwiftUI

/// Descente du Journal à revivre dans le décor du jeu.
struct ReliveJob: Identifiable {
    let id = UUID()
    let track: DayTrack
    let segment: Segment
    let resort: Resort?
}

/// Choix d'une descente de la journée.
struct RelivePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PisteStore.self) private var pistes
    let track: DayTrack
    let resort: Resort?
    @State private var names: [Int: Piste] = [:]
    @State private var job: ReliveJob?

    private var runs: [Segment] { track.segments.filter { $0.kind == .run } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(runs.enumerated()), id: \.element.id) { number, run in
                        Button { job = ReliveJob(track: track, segment: run, resort: resort) } label: {
                            HStack {
                                Circle().fill(names[run.id].map { Color(Difficulty($0.d).color) } ?? Color.gray.opacity(0.4)).frame(width: 12, height: 12)
                                VStack(alignment: .leading) {
                                    Text(names[run.id]?.n ?? String(localized: "Descente \(number + 1)")).font(.headline)
                                    Text(verbatim: "\(track.points[run.start].time.formatted(date: .omitted, time: .shortened)) · ↓ \(Format.meters(run.vertical)) m · \(Format.speed(run.maxSpeed)) km/h")
                                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                                }
                                Spacer()
                                Image(systemName: "play.fill").font(.subheadline.bold()).frame(width: 39, height: 39)
                                    .foregroundStyle(Alpine.ink).background(Alpine.lime, in: .circle)
                            }.frame(minHeight: 52).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                } footer: {
                    Text("Votre vitesse et votre trajectoire viennent du GPS. Le décor est celui du jeu.")
                }
            }
            .snowBackground()
            .overlay { if runs.isEmpty { ContentUnavailableView("Aucune descente", systemImage: "figure.skiing.downhill") } }
            .navigationTitle("Revivre une descente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fermer") { dismiss() } }
            .fullScreenCover(item: $job) { ReliveView(job: $0) }
            .task {
                for run in runs where run.end < track.points.count {
                    names[run.id] = pistes.piste(for: track.points[run.start...run.end])
                    await Task.yield()
                }
            }
        }
    }
}

/// La descente enregistrée, rejouée par l'avatar du jeu. Rien ne se pilote ici.
struct ReliveView: View {
    let job: ReliveJob
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @Environment(PisteStore.self) private var pistes
    @AppStorage("game.avatar") private var avatar = SkiStyle.alpine
    @AppStorage("game.sky") private var sky = SkiSky.clear
    @AppStorage("game.sound") private var audible = true
    @AppStorage("game.music") private var music = true
    @State private var relive: SkiRelive?
    @State private var world: SkiWorld?
    @State private var failed = false
    @State private var time = 0.0
    @State private var playing = false
    @State private var rate = 1.0
    @State private var filming = false
    @State private var sound = SkiSound()
    private let export = VideoExport.shared

    private var map: ResortMap? { job.resort.map { pistes.map(for: $0) } }

    var body: some View {
        ZStack {
            Alpine.ink.ignoresSafeArea()
            if let relive, let world {
                SkiScene(world: world, round: relive.round(at: time, style: avatar, playing: playing), sky: sky).ignoresSafeArea()
                VStack(spacing: 0) {
                    header(relive)
                    Spacer()
                    gauges(relive.state(at: time)).padding(.horizontal, 14).padding(.bottom, 10)
                    controls(relive)
                }
            } else {
                VStack {
                    HStack { close; Spacer() }
                    Spacer()
                    if failed {
                        ContentUnavailableView("Cette descente ne peut pas être revécue", systemImage: "location.slash",
                                               description: Text("La trace GPS est trop courte ou le relief manque à cet endroit."))
                    } else { ProgressView("Préparation du décor") }
                    Spacer()
                }.padding(.horizontal, 6)
            }
        }
        .foregroundStyle(.white).tint(.white)
        .task { await load() }
        .task(id: playing) { await play() }
        .onChange(of: scene) { if scene != .active { playing = false } }
        .onChange(of: audible) { if !audible { sound.stop() } else if playing { sound.start() } }
        .onChange(of: music, initial: true) { sound.music = music }
        .onDisappear { sound.stop() }
        .sheet(isPresented: $filming) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if export.progress != nil { Text("Gardez Skiomigo ouvert pendant la création des images en 3D.").font(.footnote).foregroundStyle(.secondary) }
                        ExportResult(export: export)
                    }.padding()
                }
                .navigationTitle("Vidéo à partager").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Fermer") { filming = false } }
                .onChange(of: export.hasActivity) { if !export.hasActivity { filming = false } }
            }
        }
    }

    private func load() async {
        guard relive == nil else { return }
        let points = job.track.points, segment = job.segment, map = map
        let result = await Task.detached(priority: .userInitiated) { () -> (SkiRelive, SkiWorld)? in
            guard let relive = SkiRelive(points: points, run: segment, map: map),
                  let world = await SkiWorld.relive(relive, lifts: map?.lifts ?? []) else { return nil }
            return (relive, world)
        }.value
        guard !Task.isCancelled else { return }
        guard let result else { failed = true; return }
        (relive, world) = result
        #if DEBUG
        print("Décor", "revivre", result.0.duration, "s", result.0.stretches)
        if let start = UserDefaults.standard.string(forKey: "previewProgress").flatMap(Double.init) { time = result.0.duration * start }
        if UserDefaults.standard.bool(forKey: "previewFilm") { film(relive: result.0, whole: false); return }
        #endif
        playing = true
    }

    private func play() async {
        guard playing, let relive else { return }
        if time >= relive.duration { time = 0 }
        if audible { sound.start() }
        UIApplication.shared.isIdleTimerDisabled = true
        defer { sound.stop(); UIApplication.shared.isIdleTimerDisabled = false }
        var last: CFTimeInterval?
        for await now in SkiClock.ticks() {
            guard playing, !Task.isCancelled else { break }
            time = min(relive.duration, time + min(0.25, now - (last ?? now)) * rate)
            last = now
            let state = relive.state(at: time)
            sound.update(speed: state.speed, carve: min(1, abs(state.turning) * 1.5), brake: 0, airborne: false, fallen: false)
            if time >= relive.duration { playing = false }
        }
    }

    private func film(relive: SkiRelive, whole: Bool) {
        filming = true
        guard export.progress == nil, !export.saving else { return }
        if export.saved { export.clear() }
        guard export.video == nil else { return }
        playing = false
        // Une longue descente est accélérée pour tenir en 90 secondes.
        let rate = whole ? max(1, relive.duration / 90) : 1
        let clip = ReliveFilm.Clip(segment: job.segment, map: map, style: avatar, sky: sky, start: whole ? 0 : nil,
                                   seconds: whole ? relive.duration / rate : 20, rate: rate)
        export.create(StoryVideo(kind: .relive, track: job.track, media: [], resortName: job.resort?.name,
                                 annotations: StoryAnnotations(), relives: [clip]))
    }

    private var close: some View {
        Button("Fermer", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).frame(width: 44, height: 44)
    }

    private func header(_ relive: SkiRelive) -> some View {
        let stretch = relive.stretch(at: relive.state(at: time).distance)
        return HStack(spacing: 2) {
            close
            Spacer()
            if let stretch {
                Circle().fill(Color(uiColor: stretch.difficulty.pisteInk)).frame(width: 10, height: 10)
                Text(stretch.name.isEmpty ? String(localized: "Hors piste") : stretch.name).bold().lineLimit(1).padding(.leading, 4)
            }
            Spacer()
            Menu {
                Picker("Skieur", selection: $avatar) {
                    ForEach(SkiStyle.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                Picker("Météo", selection: $sky) {
                    ForEach(SkiSky.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                Toggle("Son", systemImage: "speaker.wave.2.fill", isOn: $audible)
                Toggle("Musique", systemImage: "music.note", isOn: $music).disabled(!audible)
            } label: { Label("Réglages du jeu", systemImage: "slider.horizontal.3").labelStyle(.iconOnly).frame(width: 44, height: 44) }
            Menu {
                Button("Extrait le plus rapide, 20 s") { film(relive: relive, whole: false) }
                Button("Descente entière") { film(relive: relive, whole: true) }
            } label: { Label("Créer la vidéo", systemImage: "film").labelStyle(.iconOnly).frame(width: 44, height: 44) }
        }
        .padding(.horizontal, 6)
        .background(LinearGradient(colors: [Alpine.ink.opacity(0.72), Alpine.ink.opacity(0)], startPoint: .top, endPoint: .bottom).ignoresSafeArea(edges: [.top, .horizontal]))
    }

    private func gauges(_ state: SkiRelive.State) -> some View {
        let point = OutingReplay.interpolate(job.track.points, index: job.track.index(at: state.date), at: state.date)
        return HStack(alignment: .bottom) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(Format.speed(state.speed)).font(.system(size: 52, weight: .black)).italic().foregroundStyle(Alpine.lime)
                Text(verbatim: "km/h").font(.subheadline.bold())
            }.padding(.horizontal, 14).background(Alpine.ink.opacity(0.78), in: .rect(cornerRadius: 18))
                .accessibilityElement(children: .combine)
            Spacer()
            VStack(alignment: .trailing) {
                Text(verbatim: "\(Format.meters(point.alt)) m").font(.headline)
                Text(state.date, format: .dateTime.hour().minute().second()).font(.subheadline)
            }.padding(10).background(Alpine.ink.opacity(0.78), in: .rect(cornerRadius: 14))
        }.monospacedDigit()
    }

    private func controls(_ relive: SkiRelive) -> some View {
        VStack(spacing: 6) {
            Slider(value: $time, in: 0...relive.duration).tint(Alpine.lime).accessibilityLabel("Descente")
            HStack(spacing: 30) {
                Picker("Rythme des descentes", selection: $rate) {
                    ForEach([0.5, 1, 2, 4], id: \.self) { Text(verbatim: "×\($0.formatted())").tag($0) }
                }.pickerStyle(.menu).frame(width: 84)
                Button(playing ? String(localized: "Pause") : String(localized: "Lecture"), systemImage: playing ? "pause.fill" : "play.fill") { playing.toggle() }
                    .labelStyle(.iconOnly).font(.title2).frame(width: 64, height: 46).foregroundStyle(Alpine.ink).background(Alpine.lime, in: .capsule)
                Text(verbatim: Format.duration(relive.duration - time)).font(.subheadline.bold()).monospacedDigit().frame(width: 84)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Alpine.ink.opacity(0.92), in: .rect(cornerRadius: 20)).padding(.horizontal, 8).padding(.bottom, 4)
    }
}
