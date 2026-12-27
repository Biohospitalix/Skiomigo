#if DEBUG
import Foundation

/// Sortie fictive pour essayer l'interface au simulateur : lancer avec `-demo YES`.
/// Elle suit de vraies pistes embarquées, avec une altitude simulée.
enum Demo {
    static func installIfRequested(in store: SessionStore) {
        guard UserDefaults.standard.bool(forKey: "demo"), store.sessions.isEmpty else { return }
        let pistes = PisteStore()
        guard let resort = pistes.resorts.first(where: { $0.name == "Les Trois Vallées" }) else { return }
        let runs = pistes.map(for: resort).runs
            .filter { !$0.n.isEmpty && $0.c.count >= 40 }
            .prefix(4)

        var engine = SkiEngine()
        var time = Date().addingTimeInterval(-3 * 3600)
        for run in runs {
            let line = run.coordinates
            var length = 0.0
            for i in 1..<line.count {
                length += Geo.distance(line[i - 1].latitude, line[i - 1].longitude, line[i].latitude, line[i].longitude)
            }
            let top = 2300.0, drop = max(120, length * 0.2)

            // Remontée : retour en ligne droite au départ.
            for step in 0..<120 {
                let f = Double(step) / 120
                let from = line[line.count - 1], to = line[0]
                time += 2
                engine.add(TrackPoint(time: time,
                                      lat: from.latitude + (to.latitude - from.latitude) * f,
                                      lon: from.longitude + (to.longitude - from.longitude) * f,
                                      alt: top - drop + drop * f, speed: 4))
            }
            var done = 0.0
            for i in 1..<line.count {
                let a = line[i - 1], b = line[i]
                let segment = Geo.distance(a.latitude, a.longitude, b.latitude, b.longitude)
                let speed = 9 + 6 * sin(done / 150)
                let steps = max(1, Int(segment / speed))
                for step in 1...steps {
                    let f = Double(step) / Double(steps)
                    time += segment / speed / Double(steps)
                    engine.add(TrackPoint(time: time,
                                          lat: a.latitude + (b.latitude - a.latitude) * f,
                                          lon: a.longitude + (b.longitude - a.longitude) * f,
                                          alt: top - drop * (done + segment * f) / length, speed: speed))
                }
                done += segment
            }
        }
        guard let first = engine.points.first else { return }
        store.save(SkiSession(startDate: first.time, source: "Démo", points: engine.points,
                              segments: engine.segments, stats: engine.stats))
    }

    /// `-mirror YES` : simule une sortie en cours sur la montre. Avec `-mirrorLost YES`, la montre ne répond plus.
    static func mirrorIfRequested(in link: LiveLink) {
        guard UserDefaults.standard.bool(forKey: "mirror") else { return }
        let lost = UserDefaults.standard.bool(forKey: "mirrorLost")
        var stats = SessionStats()
        (stats.runCount, stats.verticalDrop, stats.maxSpeed, stats.skiDistance, stats.duration) = (3, 1240, 16.4, 5300, 4520)
        link.simulate(LiveState(source: "Apple Watch", isRecording: true, startDate: Date().addingTimeInterval(-4520),
                                date: Date().addingTimeInterval(lost ? -90 : 0), speed: 11.7, altitude: 2140, phase: .run, stats: stats, heartRate: 132, profile: [2640, 2622, 2550, 2540, 2440, 2445, 2300, 2270, 2210, 2140]), lost: lost)
    }
}
#endif
