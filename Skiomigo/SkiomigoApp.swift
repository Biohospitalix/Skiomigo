import SwiftUI

@main
struct SkiomigoApp: App {
    @State private var store: SessionStore
    @State private var recorder: Recorder
    @State private var pistes = PisteStore()
    @State private var link: LiveLink
    private let notifier: RecordingNotifier

    init() {
        let store = SessionStore()
        #if DEBUG
        Demo.installIfRequested(in: store)
        #endif
        _store = State(initialValue: store)
        let recorder = Recorder(store: store)
        _recorder = State(initialValue: recorder)
        // Créée au lancement : la montre peut réveiller l'appli en arrière-plan.
        let link = LiveLink(recorder: recorder)
        link.stopRecording = { PhoneRecording.stop(recorder, store) }
        let notifier = RecordingNotifier(recorder: recorder, link: link)
        self.notifier = notifier
        link.remoteChanged = { notifier.refresh() }
        recorder.autoStop = {
            let saved = PhoneRecording.stop(recorder, store)
            link.publish()
            guard saved else { notifier.refresh(); return }
            notifier.refresh()
            RecordingNotifier.post("auto", String(localized: "Sortie terminée"),
                                   String(localized: "Arrêt automatique : la sortie est enregistrée."))
        }
        recorder.pauseChanged = { paused in
            notifier.refresh()
            if paused {
                RecordingNotifier.post("auto", String(localized: "En pause"),
                                       String(localized: "L'enregistrement reprendra dès que vous repartez."))
            }
        }
        #if DEBUG
        Demo.mirrorIfRequested(in: link)
        #endif
        _link = State(initialValue: link)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(recorder)
                .environment(pistes)
                .environment(link)
        }
    }
}

struct RootView: View {
    @AppStorage("welcomeComplete") private var welcomed = false
    @Environment(\.scenePhase) private var scene
    @Environment(Recorder.self) private var recorder
    @Environment(LiveLink.self) private var link
    #if DEBUG
    @State private var gamePreview: SkiGameDay?
    @State private var groomPreview: GroomJob?
    @State private var relivePreview: ReliveJob?
    @State private var storyPreview: DayTrack?
    #endif
    @Environment(PisteStore.self) private var pistes
    @AppStorage("resort") private var selectedID = ""
    @AppStorage("defaultResort") private var favoriteID = ""
    @Environment(SessionStore.self) private var store
    @State private var tab = UserDefaults.standard.string(forKey: "tab") ?? "pistes"

    var body: some View {
        Group {
            if !welcomed && store.sessions.isEmpty && store.pending == nil && !recorder.isRecording && link.mirrored == nil {
                Welcome { welcomed = true }
            } else {
                tabs.onAppear { welcomed = true }
            }
        }
        #if DEBUG
        .onAppear {
            if UserDefaults.standard.bool(forKey: "demo"),
               let id = UserDefaults.standard.string(forKey: "previewDomain"),
               let resort = pistes.resorts.first(where: { $0.id == id }) {
                // Dameuse : -previewGroom powder ou bumps.
                if let scene = UserDefaults.standard.string(forKey: "previewGroom").flatMap(GroomScene.init) {
                    groomPreview = GroomJob(resort: resort, map: pistes.map(for: resort), scene: scene)
                    return
                }
                let rows = SkiCatalogue.entries(pistes.map(for: resort), heights: resort.offset != nil ? [] : SkiCatalogue.profiles[id] ?? [])
                let name = UserDefaults.standard.string(forKey: "previewRun") ?? ""
                if let entry = rows.first(where: { $0.name == name }) ?? rows.max(by: { $0.course.length < $1.course.length }) {
                    gamePreview = SkiGameDay(course: entry.course)
                }
            } else if UserDefaults.standard.bool(forKey: "demo"), let number = UserDefaults.standard.string(forKey: "previewRelive").flatMap(Int.init),
                      let item = store.sessions.first(where: { $0.source == "Démo" }) {
                // Descente revécue : -previewRelive 0. Montage de la journée : -previewRelive 99, et -previewFilm YES pour lancer la vidéo.
                let track = DayTrack(day: item.startDate, sessions: store.day(item.startDate)), runs = track.segments.filter { $0.kind == .run }
                if number == 99 { storyPreview = track }
                else if runs.indices.contains(number) {
                    relivePreview = ReliveJob(track: track, segment: runs[number], resort: pistes.resorts.first { $0.name == "Les Trois Vallées" })
                }
            } else if UserDefaults.standard.bool(forKey: "demo"), UserDefaults.standard.bool(forKey: "previewGame"),
               let item = store.sessions.first(where: { $0.source == "Démo" }), let demo = store.detail(item.id) {
                gamePreview = SkiGameDay(points: demo.points, segments: demo.segments)
            }
        }
        .fullScreenCover(item: $gamePreview) { SkiGameView(day: $0) }
        .fullScreenCover(item: $groomPreview) { GroomView(job: $0) }
        .fullScreenCover(item: $relivePreview) { ReliveView(job: $0) }
        .sheet(isPresented: Binding(get: { storyPreview != nil }, set: { if !$0 { storyPreview = nil } })) {
            if let storyPreview { ShareVideoView(track: storyPreview, resort: pistes.resorts.first { $0.name == "Les Trois Vallées" }, photos: []) }
        }
        #endif
        .onChange(of: scene) { if scene == .background { recorder.checkpoint() } }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Plans", systemImage: "map.fill", value: "pistes") {
                PistesView(openTracker: { tab = "ski" })
            }
            Tab("Jouer", systemImage: "gamecontroller.fill", value: "play") {
                CoursePicker(initial: pistes.resorts.first { $0.id == selectedID }
                    ?? pistes.resorts.first { $0.id == favoriteID }, standalone: true)
            }
            Tab("Suivi", systemImage: "figure.skiing.downhill", value: "ski") { LiveView() }
            Tab("Journal", systemImage: "book.closed", value: "journal") { HistoryView() }
            Tab("Communauté", systemImage: "person.3.fill", value: "community") { CommunityView() }
        }
        .onChange(of: recorder.isRecording || link.mirrored != nil, initial: true) {
            if recorder.isRecording || link.mirrored != nil { tab = "ski" }
        }
        .tint(Theme.accent)
        .recordingAlerts(store) {
            if let pending = store.pending, store.finish(pending), HealthSync.isEnabled { PhoneRecording.sync(pending, store) }
        }
        .sheet(isPresented: Binding(get: { store.finished != nil }, set: { if !$0 { store.finished = nil } })) {
            NavigationStack {
                if let id = store.finished, let session = store.detail(id) {
                    SessionView(session: session).toolbar { Button("Fermer") { store.finished = nil } }
                }
            }.tint(Theme.accent)
        }
    }
}
