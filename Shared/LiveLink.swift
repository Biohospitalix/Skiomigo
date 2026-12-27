import Foundation
import Observation
import WatchConnectivity

/// Ce que l'appareil qui enregistre montre à l'autre, une fois par seconde.
struct LiveState: Codable, Equatable {
    var source: String
    var isRecording: Bool
    var startDate: Date
    var date: Date
    var speed: Double
    var altitude: Double?
    var phase: Segment.Kind?
    var stats: SessionStats
    var heartRate: Double
    var isPaused: Bool?
    var validGPS: Bool?
    var profile: [Double]?
}

/// Liaison iPhone ↔ Apple Watch : suivi en direct, arrêt à distance, fichiers des sorties.
@Observable
final class LiveLink: NSObject, WCSessionDelegate {
    /// Dernier état reçu de l'autre appareil.
    private(set) var remote: LiveState?
    private(set) var isReachable = false

    /// Complètent l'envoi et exécutent les demandes venues de l'autre appareil.
    @ObservationIgnored var heartRate: () -> Double = { 0 }
    @ObservationIgnored var calories: () -> Double = { 0 }
    @ObservationIgnored var stopRecording: () -> Bool = { false }
    private(set) var stopping = false
    /// Dernières nouvelles que l'on a choisi d'ignorer pour démarrer ici.
    private var forgotten = Date.distantPast
    @ObservationIgnored private var lastRetry = Date.distantPast
    @ObservationIgnored private var samples: [Double] = []
    @ObservationIgnored private var sampledAt = Date.distantPast
    @ObservationIgnored var remoteChanged: () -> Void = {}

    @ObservationIgnored private let recorder: Recorder
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var sent: LiveState?
    @ObservationIgnored private var lastContext = Date.distantPast

    init(recorder: Recorder) {
        self.recorder = recorder
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.publish() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// L'enregistrement en cours sur l'autre appareil. Oublié après 30 min sans nouvelles.
    var mirrored: LiveState? {
        guard !recorder.isRecording, let remote, remote.isRecording, remote.date > forgotten,
              Date().timeIntervalSince(remote.date) < 1800 else { return nil }
        return remote
    }

    /// Sans nouvelles depuis une minute, l'autre appareil est peut-être éteint : on peut démarrer ici.
    /// S'il enregistre toujours, le Journal ne compte pas deux fois les descentes communes.
    func isLost(at date: Date) -> Bool {
        mirrored.map { date.timeIntervalSince($0.date) > 60 } ?? false
    }

    /// Ignore l'enregistrement distant jusqu'à ce que l'autre appareil redonne des nouvelles.
    func forgetRemote() { forgotten = remote?.date ?? .distantPast }

    func stopRemote() {
        guard let remote, !stopping else { return }
        guard WCSession.default.isReachable else { stopResult(false); return }
        stopping = true
        WCSession.default.sendMessage(["stop": remote.startDate.timeIntervalSinceReferenceDate], replyHandler: { answer in
            DispatchQueue.main.async { self.stopResult(answer["saved"] as? Bool == true) }
        }, errorHandler: { _ in DispatchQueue.main.async { self.stopResult(false) } })
    }

    private func stopResult(_ saved: Bool) {
        stopping = false
        if !saved { recorder.store.issue = String(localized: "Arrêt non confirmé") }
    }

    #if os(watchOS)
    func flush() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        lastRetry = Date()
        let sent = Set(session.outstandingFileTransfers.compactMap { $0.file.metadata?["id"] as? String })
        for item in recorder.store.sessions where item.awaitingPhone && !sent.contains(item.id.uuidString) {
            session.transferFile(recorder.store.url(item.id), metadata: ["id": item.id.uuidString])
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let key = userInfo["received"] as? String, let id = UUID(uuidString: key) else { return }
        DispatchQueue.main.async {
            let store = self.recorder.store
            // Santé peut terminer après la première copie du fichier.
            let resend = userInfo["deleted"] as? Bool != true && userInfo["health"] as? Bool == false && store.detail(id)?.savedToHealth == true
            store.update(id) { $0.awaitingPhone = resend }
            if resend { self.flush() }
        }
    }
    #endif

    func publish() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        #if os(watchOS)
        if Date().timeIntervalSince(lastRetry) > 600 { flush() }
        #endif
        var state: LiveState
        if recorder.isRecording, let startDate = recorder.startDate {
            if sent?.startDate != startDate { samples = []; sampledAt = .distantPast }
            if let alt = recorder.altitude, recorder.hasFix(at: .now), Date().timeIntervalSince(sampledAt) >= 5 {
                samples.append(alt)
                if samples.count > 120 { samples.removeFirst() }
                sampledAt = Date()
            }
            var stats = recorder.stats
            if calories() > 0 { stats.calories = calories() }
            state = LiveState(source: recorder.source, isRecording: true, startDate: startDate, date: Date(),
                              speed: recorder.speed, altitude: recorder.altitude, phase: recorder.phase,
                              stats: stats, heartRate: heartRate(), isPaused: recorder.isPaused, validGPS: recorder.hasFix(at: .now), profile: samples)
        } else if let last = sent, last.isRecording {
            // Dernier envoi : la sortie est terminée.
            state = last
            state.isRecording = false
            state.date = Date()
        } else {
            return
        }
        guard let data = try? JSONEncoder().encode(state) else { return }
        if session.isReachable {
            session.sendMessageData(data, replyHandler: nil, errorHandler: nil)
        }
        // Le contexte est retrouvé à l'ouverture de l'autre appli ; inutile de le changer chaque seconde.
        if !state.isRecording || sent?.isRecording != true || Date().timeIntervalSince(lastContext) > 5 {
            lastContext = Date()
            updateContext(data)
        }
        sent = state
    }

    /// Le contexte remplace le précédent : l'iPhone y joint toujours ses réglages.
    private func updateContext(_ live: Data?) {
        var context: [String: Any] = [:]
        context["live"] = live
        #if os(iOS)
        context["idle"] = try? JSONEncoder().encode(IdleSettings.current)
        #endif
        guard WCSession.default.activationState == .activated else { return }
        try? WCSession.default.updateApplicationContext(context)
    }

    #if os(iOS)
    /// Envoie à la montre les réglages qui viennent de changer.
    func sendSettings() {
        updateContext(sent.flatMap { try? JSONEncoder().encode($0) })
    }
    #else
    private func receiveSettings(_ data: Data?) {
        guard let data, let settings = try? JSONDecoder().decode(IdleSettings.self, from: data) else { return }
        DispatchQueue.main.async { settings.save() }
    }
    #endif

    private func receive(_ data: Data?) {
        guard let data, let state = try? JSONDecoder().decode(LiveState.self, from: data) else { return }
        DispatchQueue.main.async {
            if let remote = self.remote, state.date < remote.date { return }
            self.remote = state
            self.remoteChanged()
        }
    }

    #if DEBUG
    func simulate(_ state: LiveState, lost: Bool = false) {
        remote = state
        if lost { return }
        // Une démo reste active le temps de parcourir les écrans.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard let self, self.remote?.startDate == state.startDate else { timer.invalidate(); return }
            self.remote?.date = Date()
            self.remote?.stats.duration += 1
        }
    }
    #endif

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        receive(session.receivedApplicationContext["live"] as? Data)
        #if os(watchOS)
        receiveSettings(session.receivedApplicationContext["idle"] as? Data)
        #endif
        let reachable = session.isReachable
        DispatchQueue.main.async {
            self.isReachable = reachable
            #if os(iOS)
            self.sendSettings()
            #else
            self.flush()
            #endif
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        DispatchQueue.main.async {
            self.isReachable = reachable
            #if os(watchOS)
            if reachable { self.flush() }
            #endif
        }
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        receive(messageData)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext["live"] as? Data)
        #if os(watchOS)
        receiveSettings(applicationContext["idle"] as? Data)
        #endif
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard let start = message["stop"] as? Double else { replyHandler(["saved": false]); return }
        DispatchQueue.main.async {
            guard self.recorder.isRecording,
                  self.recorder.startDate?.timeIntervalSinceReferenceDate == start else { replyHandler(["saved": false]); return }
            let saved = self.stopRecording()
            self.publish()
            replyHandler(["saved": saved])
        }
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // Le fichier est supprimé au retour : on le lit avant de changer de fil.
        let copy = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        guard (try? FileManager.default.copyItem(at: file.fileURL, to: copy)) != nil else { return }
        DispatchQueue.main.async {
            if let id = self.recorder.store.importFile(copy), session.activationState == .activated {
                let saved = self.recorder.store.detail(id)
                let health = saved?.savedToHealth == true
                session.transferUserInfo(["received": id.uuidString, "health": health,
                                          "deleted": saved == nil])
            }
            try? FileManager.default.removeItem(at: copy)
        }
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
