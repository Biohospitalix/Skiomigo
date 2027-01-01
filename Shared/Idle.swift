import Foundation

/// Réglages de la pause et de l'arrêt automatiques, en minutes. 0 : jamais.
struct IdleSettings: Codable, Equatable {
    var pauseAfter = 5
    /// En fin de journée (à partir de `lateTime`), on arrête plus vite.
    var lateIdle = 15
    /// Heure de fin de journée, en minutes depuis minuit.
    var lateTime = 16 * 60 + 30
    var maxIdle = 90

    static var current: IdleSettings {
        var settings = IdleSettings()
        let defaults = UserDefaults.standard
        func read(_ key: String, _ value: inout Int) {
            if let stored = defaults.object(forKey: key) as? Int { value = stored }
        }
        read("pauseAfter", &settings.pauseAfter)
        read("lateIdle", &settings.lateIdle)
        read("lateTime", &settings.lateTime)
        read("maxIdle", &settings.maxIdle)
        return settings
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(pauseAfter, forKey: "pauseAfter")
        defaults.set(lateIdle, forKey: "lateIdle")
        defaults.set(lateTime, forKey: "lateTime")
        defaults.set(maxIdle, forKey: "maxIdle")
    }

    func shouldPause(idle: TimeInterval) -> Bool {
        pauseAfter > 0 && idle > Double(pauseAfter * 60)
    }

    func shouldStop(idle: TimeInterval, at now: Date, calendar: Calendar = .current) -> Bool {
        if maxIdle > 0, idle >= Double(maxIdle * 60) { return true }
        let time = calendar.dateComponents([.hour, .minute], from: now)
        let minutes = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        return lateIdle > 0 && minutes >= lateTime && idle >= Double(lateIdle * 60)
    }
}
