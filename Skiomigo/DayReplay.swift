import Foundation

/// Toutes les sorties d'une même journée mises bout à bout.
struct DayTrack {
    let points: [TrackPoint]
    let segments: [Segment]
    /// Moments sans bouger.
    let pauses: [ClosedRange<Date>]

    init(day: Date, sessions: [SkiSession]) {
        let same = sessions.filter { Calendar.current.isDate($0.startDate, inSameDayAs: day) }
        if same.count == 1, let session = same.first {
            points = session.points
            segments = session.segments
            pauses = Pauses.find(in: points)
            return
        }

        // Les trous GPS restent disponibles pour l'autre appareil.
        var blocks: [([TrackPoint], UUID)] = []
        for session in same {
            let samples = session.points
            guard !samples.isEmpty else { continue }
            var start = 0
            for i in samples.indices.dropFirst() where samples[i].time.timeIntervalSince(samples[i-1].time) > 30 {
                blocks.append((Array(samples[start..<i]), session.id))
                start = i
            }
            blocks.append((Array(samples[start...]), session.id))
        }
        blocks.sort { a, b in
            if a.0[0].time != b.0[0].time { return a.0[0].time < b.0[0].time }
            if a.0.count != b.0.count { return a.0.count > b.0.count }
            return a.1.uuidString < b.1.uuidString
        }
        var points: [TrackPoint] = []
        var segments: [Segment] = []
        var engine = SkiEngine()
        func finishBlock() {
            let offset = points.count
            for var segment in engine.segments {
                segment.start += offset
                segment.end += offset
                segments.append(segment)
            }
            points += engine.points
            engine = SkiEngine()
        }
        for (block, _) in blocks {
            guard let last = engine.points.last, block[0].time <= last.time else {
                finishBlock()
                for point in block { engine.add(point) }
                continue
            }
            // Continuer le même segment sans compter le décalage entre baromètres.
            guard let next = block.firstIndex(where: { $0.time > last.time }) else { continue }
            let a = block[next - 1], b = block[next]
            let fraction = last.time.timeIntervalSince(a.time) / b.time.timeIntervalSince(a.time)
            let offset = last.alt - (a.alt + fraction * (b.alt - a.alt))
            for var point in block[next...] {
                point.alt += offset
                engine.add(point)
            }
        }
        finishBlock()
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

/// Seuls les bilans restent en mémoire dans le Journal.
struct SkiDaySummary {
    var verticalDrop = 0.0
    var skiDistance = 0.0
    var runCount = 0
    var maxSpeed = 0.0
    var outings = 0
    var profile: [Double] = []

    init(_ item: SessionSummary) {
        verticalDrop = item.stats.verticalDrop
        skiDistance = item.stats.skiDistance
        runCount = item.stats.runCount
        maxSpeed = item.stats.maxSpeed
        outings = 1
        profile = item.profile
    }

    init(day: Date, sessions: [SkiSession]) {
        let track = DayTrack(day: day, sessions: sessions)
        profile = stride(from: 0, to: track.points.count, by: max(1, track.points.count / 100)).map { track.points[$0].alt }
        for segment in track.segments where segment.kind == .run {
            verticalDrop += segment.vertical
            skiDistance += segment.distance
            runCount += 1
            maxSpeed = max(maxSpeed, segment.maxSpeed)
        }
        var end = Date.distantPast
        for session in sessions.sorted(by: { $0.startDate < $1.startDate }) {
            if session.startDate > end { outings += 1 }
            end = max(end, session.points.last?.time ?? session.startDate)
        }
    }
}
