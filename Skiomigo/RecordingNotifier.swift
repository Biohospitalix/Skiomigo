import ActivityKit
import UserNotifications

/// Signale en permanence qu'une sortie est enregistrée : activité en direct sur l'écran
/// verrouillé (reprise par la montre), ou notification si la montre a démarré seule
/// pendant que l'iPhone était en arrière-plan.
final class RecordingNotifier {
    private let recorder: Recorder
    private let link: LiveLink
    private var activity: Activity<RecordingAttributes>?
    private var timer: Timer?
    private var shown: RecordingAttributes.ContentState?
    private var notified = false
    private var refreshed = Date.distantPast

    init(recorder: Recorder, link: LiveLink) {
        (self.recorder, self.link) = (recorder, link)
        // Restes d'une appli fermée pendant un enregistrement.
        for old in Activity<RecordingAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    static func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func post(_ id: String, _ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// Sans mise à jour dans ce délai (appli fermée), l'activité ne prétend plus enregistrer.
    /// iOS n'applique la péremption qu'environ deux minutes après la dernière nouvelle.
    private func content(_ state: RecordingAttributes.ContentState) -> ActivityContent<RecordingAttributes.ContentState> {
        ActivityContent(state: state, staleDate: Date().addingTimeInterval(60))
    }

    func refresh() {
        guard let state = current else { return end() }
        if let activity {
            // À l'arrêt rien ne change, mais il faut confirmer que l'appli tourne toujours.
            guard state != shown || Date().timeIntervalSince(refreshed) > 20 else { return }
            (shown, refreshed) = (state, Date())
            let update = content(state)
            Task { await activity.update(update) }
        } else {
            // Refusé par iOS quand l'appli n'est pas à l'écran.
            activity = try? Activity.request(attributes: RecordingAttributes(interrupted: String(localized: "Sans nouvelles : ouvrez Skiomigo")),
                                             content: content(state))
            if activity != nil {
                (shown, refreshed) = (state, Date())
            } else if !recorder.isRecording, !notified {
                notified = true
                Self.post("recording", String(localized: "Enregistrement en cours"),
                          String(localized: "Votre Apple Watch enregistre la sortie."))
            }
        }
    }

    private func end() {
        if notified {
            notified = false
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["recording"])
        }
        guard let activity else { return }
        (self.activity, shown) = (nil, nil)
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    private var current: RecordingAttributes.ContentState? {
        let watch = link.mirrored
        guard recorder.isRecording || watch != nil else { return nil }
        let stats = watch?.stats ?? recorder.stats
        let paused = watch.map { $0.isPaused == true } ?? recorder.isPaused
        let stale = watch.map { Date().timeIntervalSince($0.date) > 10 } ?? false
        let valid = !stale && (watch.map { $0.validGPS != false } ?? recorder.hasFix(at: .now))
        let speed = watch?.speed ?? recorder.speed
        // Le chronomètre tourne seul : on ne le recale qu'à la minute près.
        let start = watch?.startDate ?? recorder.startDate ?? .now
        let pausedTime = max(0, Date().timeIntervalSince(start) - stats.duration)
        let timerStart = start.addingTimeInterval((pausedTime / 60).rounded(.down) * 60)
        return .init(title: stale ? String(localized: "Connexion perdue") : paused ? String(localized: "En pause") : !valid ? String(localized: "Recherche GPS…") : String(localized: "Enregistrement en cours"),
                     speed: valid ? Format.speed(speed) : "–", vertical: Format.meters(stats.verticalDrop),
                     runs: stats.runCount, paused: paused, timerStart: timerStart)
    }
}
