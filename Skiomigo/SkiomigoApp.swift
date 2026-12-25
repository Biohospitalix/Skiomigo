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
    @State private var coffee = Coffee()
    @Environment(SessionStore.self) private var store
    @State private var tab = UserDefaults.standard.string(forKey: "tab") ?? "ski"

    var body: some View {
        Group {
            if !welcomed && store.sessions.isEmpty && store.pending == nil && !recorder.isRecording && link.mirrored == nil {
                Welcome { welcomed = true }
            } else {
                tabs.onAppear { welcomed = true }
            }
        }
        .onChange(of: scene) { if scene == .background { recorder.checkpoint() } }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Ski", systemImage: "figure.skiing.downhill", value: "ski") { LiveView() }
            Tab("Pistes", systemImage: "signpost.right.and.left", value: "pistes") { PistesView() }
            Tab("Journal", systemImage: "book.closed", value: "journal") { HistoryView() }
            Tab("Communauté", systemImage: "person.3.fill", value: "community") { CommunityView() }
        }
        .tint(Theme.accent)
        .environment(coffee)
        .task { await coffee.observe() }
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
