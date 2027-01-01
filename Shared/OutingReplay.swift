// Alpsmigo · core/outings/apple/OutingReplay.swift · modifier la source commune.
import Foundation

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

protocol OutingPhotoTrack {
    var points: [TrackPoint] { get }
    func index(at time: Date) -> Int
}


enum OutingReplay {
    static func sections<T>(_ samples: [T], split: (T, T) -> Bool) -> [Range<Int>] {
        guard !samples.isEmpty else { return [] }
        var result: [Range<Int>] = []
        var start = 0
        for i in samples.indices.dropFirst() where split(samples[i - 1], samples[i]) {
            result.append(start..<i)
            start = i
        }
        result.append(start..<samples.count)
        return result
    }

    // The last sample at or before the cursor, clamped to the available range.
    static func index<T>(_ samples: [T], at time: Double, timestamp: (T) -> Double) -> Int? {
        guard !samples.isEmpty, time.isFinite else { return nil }
        var low = 0, high = samples.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if timestamp(samples[mid]) <= time { low = mid } else { high = mid - 1 }
        }
        return low
    }

    static func nearest<T>(_ samples: [T], at time: Double, timestamp: (T) -> Double) -> Int? {
        guard let first = samples.first, let last = samples.last,
              timestamp(first) <= time, time <= timestamp(last),
              let i = index(samples, at: time, timestamp: timestamp) else { return nil }
        if i + 1 < samples.count, time - timestamp(samples[i]) >= timestamp(samples[i + 1]) - time { return i + 1 }
        return i
    }

    static func interpolate(_ points: [TrackPoint], index: Int, at time: Date) -> TrackPoint {
        var point = points[index]
        guard index + 1 < points.count else { return point }
        let next = points[index + 1]
        let gap = next.time.timeIntervalSince(point.time)
        guard gap > 0, gap <= 30 else { return point }
        let share = min(1, max(0, time.timeIntervalSince(point.time) / gap))
        point.lat += (next.lat - point.lat) * share
        let delta = (next.lon - point.lon + 540).truncatingRemainder(dividingBy: 360) - 180
        point.lon += delta * share
        if point.lon > 180 { point.lon -= 360 }
        if point.lon < -180 { point.lon += 360 }
        point.alt += (next.alt - point.alt) * share
        point.speed += (next.speed - point.speed) * share
        return point
    }

    static func advance(_ time: Date, elapsed: Double, rate: Double, end: Date,
                        boundary: Date?, pauses: [ClosedRange<Date>]) -> (time: Date, pause: ClosedRange<Date>?) {
        var next = min(time.addingTimeInterval(max(0, elapsed * rate)), boundary ?? end)
        let pause = pauses.first { $0.upperBound > time && $0.lowerBound <= next }
        if let pause { next = pause.upperBound.addingTimeInterval(1) }
        return (min(next, end), pause)
    }

    static func step<T>(position: Double, end: Double, speed: Double, elapsed: Double,
                        includeStart: Bool, memories: [T], index: (T) -> Int) -> (Double, T?) {
        let next = min(end, position + speed * end * elapsed / 30)
        let memory = memories.first {
            let offset = Double(index($0))
            return offset <= next && (offset > position || (includeStart && position == 0 && offset == 0))
        }
        return (memory.map { Double(index($0)) } ?? next, memory)
    }
}
