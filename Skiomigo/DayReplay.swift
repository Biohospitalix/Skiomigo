import Foundation

/// Toutes les sorties d'une même journée mises bout à bout.
struct DayTrack: OutingPhotoTrack {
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
            for range in OutingReplay.sections(session.points, split: { $1.time.timeIntervalSince($0.time) > 30 }) {
                blocks.append((Array(session.points[range]), session.id))
            }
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
            let offset = last.alt - OutingReplay.interpolate(block, index: next - 1, at: last.time).alt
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
        OutingReplay.index(points, at: time.timeIntervalSinceReferenceDate) { $0.time.timeIntervalSinceReferenceDate } ?? 0
    }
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
