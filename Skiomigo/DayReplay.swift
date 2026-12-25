import Foundation

/// Toutes les sorties d'une même journée mises bout à bout.
struct DayTrack {
    let points: [TrackPoint]
    let segments: [Segment]
    /// Moments sans bouger.
    let pauses: [ClosedRange<Date>]

    init(day: Date, sessions: [SkiSession]) {
        // Conserver les parties exclusives de chaque appareil, même en cas de doublon partiel.
        var covered: [ClosedRange<Date>] = []
        var pieces: [([TrackPoint], [Segment])] = []
        let same = sessions.filter { Calendar.current.isDate($0.startDate, inSameDayAs: day) }
        for session in same.sorted(by: { $0.points.count > $1.points.count }) {
            var start: Int?
            func appendPiece(through end: Int) {
                guard let first = start else { return }
                let slice = session.points[first...end]
                if slice.count == session.points.count {
                    pieces.append((session.points, session.segments))
                } else {
                    var engine = SkiEngine()
                    for point in slice { engine.add(point) }
                    pieces.append((engine.points, engine.segments))
                }
                covered.append(session.points[first].time...session.points[end].time)
                start = nil
            }
            for (i, point) in session.points.enumerated() {
                if covered.contains(where: { $0.contains(point.time) }) { appendPiece(through: i - 1) }
                else if start == nil { start = i }
            }
            appendPiece(through: session.points.count - 1)
        }
        var points: [TrackPoint] = []
        var segments: [Segment] = []
        for (part, sections) in pieces.sorted(by: { $0.0[0].time < $1.0[0].time }) {
            let offset = points.count
            segments += sections.map { segment in
                var moved = segment
                moved.start += offset
                moved.end += offset
                return moved
            }
            points += part
        }
        self.points = points
        self.segments = segments
        self.pauses = Pauses.find(in: points)
    }

    /// Dernier point enregistré à cet instant.
    func index(at time: Date) -> Int {
        var low = 0, high = points.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if points[middle].time <= time { low = middle } else { high = middle - 1 }
        }
        return max(0, low)
    }
}

/// 3 s d'ouverture, 4 respirations chiffrées, jusqu'à 6 s de replay, 4 s de bilan.
enum StoryTiming {
    static func selection(_ count: Int) -> [Int] {
        guard count > 16 else { return Array(0..<count) }
        return (0..<16).map { $0 * (count - 1) / 15 }
    }
    struct Candidate {
        let date: Date
        let lat, lon: Double
        let score: Int
        var burst: String? = nil
    }

    /// Choisir d’abord la meilleure couverture puis répartir les prises dans le temps et l’espace.
    static func automatic(_ items: [Candidate]) -> [Int] {
        var remaining = Array(items.indices)
        var selected: [Int] = []
        var diversity = Array(repeating: 12.0, count: items.count)
        while selected.count < 16, let best = remaining.max(by: {
            Double(items[$0].score) + diversity[$0] < Double(items[$1].score) + diversity[$1]
        }) {
            selected.append(best)
            let a = items[best]
            remaining.removeAll { i in
                let b = items[i]
                let seconds = abs(a.date.timeIntervalSince(b.date))
                let meters = Geo.distance(a.lat, a.lon, b.lat, b.lon)
                if i == best || (a.burst != nil && a.burst == b.burst)
                    || seconds < 90 || (seconds < 900 && meters < 120) { return true }
                let variety = min(7, seconds / 600) + min(5, meters / 200)
                diversity[i] = min(diversity[i], variety)
                return false
            }
        }
        return selected.sorted { items[$0].date < items[$1].date }
    }

    static func slot(_ count: Int) -> Double { min(6, 37 / Double(max(1, count))) }
    static func beat(content: Double) -> Double { max(2.25, (31 - 7 - content) / 4) }
}
