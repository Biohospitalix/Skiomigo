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

/// Repère le dernier vrai déplacement : le GPS bouge un peu même à l'arrêt.
struct IdleDetector {
    private var anchor: (lat: Double, lon: Double, alt: Double)?
    private(set) var lastMovement: Date

    init(start: Date) { lastMovement = start }

    /// Vrai si cette position marque un déplacement.
    mutating func see(lat: Double, lon: Double, alt: Double, accuracy: Double, time: Date) -> Bool {
        guard let anchor else {
            self.anchor = (lat, lon, alt)
            return false
        }
        guard Geo.distance(anchor.lat, anchor.lon, lat, lon) > max(40, accuracy * 2)
                || abs(alt - anchor.alt) > 25 else { return false }
        self.anchor = (lat, lon, alt)
        lastMovement = time
        return true
    }
}

/// Moments où le skieur ne bougeait pas, pour les sauter quand on revit la journée.
enum Pauses {
    static func find(in points: [TrackPoint], minimum: TimeInterval = 45, radius: Double = 30) -> [ClosedRange<Date>] {
        var pauses: [ClosedRange<Date>] = []
        func add(_ from: Date, _ to: Date) {
            guard to.timeIntervalSince(from) >= minimum else { return }
            if let last = pauses.last, from.timeIntervalSince(last.upperBound) < 5 {
                pauses[pauses.count - 1] = last.lowerBound...to
            } else {
                pauses.append(from...to)
            }
        }
        var anchor = 0
        for i in points.indices.dropFirst() {
            let gap = points[i].time.timeIntervalSince(points[i - 1].time)
            if gap > 60 {
                // Rien d'enregistré : pause automatique ou application fermée.
                add(points[anchor].time, points[i].time)
                anchor = i
            } else if points[anchor].distance(to: points[i]) > radius {
                add(points[anchor].time, points[i - 1].time)
                anchor = i
            }
        }
        if let last = points.last, !points.isEmpty { add(points[anchor].time, last.time) }
        return pauses
    }
}
