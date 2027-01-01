import Foundation

/// Une lecture à la fois, sans réécrire les anciennes traces ni leurs résumés.
struct ArchiveEntry {
    let id: UUID
    let date: Date
    let url: URL

    func read() -> SkiSession? {
        guard let session = SessionStore.read(url), session.id == id else { return nil }
        return session.forJournal()
    }
}

extension SessionStore {
    var archiveEntries: [ArchiveEntry] {
        sessions.map { ArchiveEntry(id: $0.id, date: $0.startDate, url: url($0.id)) }
    }
}

enum ExplorationPeriod: CaseIterable {
    case today, season, all

    func includes(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> Bool {
        switch self {
        case .today: return calendar.isDate(date, inSameDayAs: now)
        case .all: return true
        case .season:
            func year(_ day: Date) -> Int {
                calendar.component(.year, from: day) - (calendar.component(.month, from: day) < 7 ? 1 : 0)
            }
            return year(date) == year(now)
        }
    }
}

struct TrailKey: Hashable {
    let name: String
    let lift: Bool

    init(_ name: String, lift: Bool = false) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lift = lift
    }
}

struct Exploration {
    enum Status { case unknown, partial, complete }
    struct Trail {
        let key: TrailKey
        let difficulty: Difficulty
        let fraction: Double
        var status: Status { fraction >= 0.8 ? .complete : fraction > 0 ? .partial : .unknown }
    }
    let trails: [Trail]
    let unreadable: Int
    let id = UUID()

    // Grille métrique locale. Chaque échantillon représente ~12 m de tracé,
    // indépendamment de la densité des sommets OpenStreetMap.
    private struct Cell: Hashable { let x, y: Int }
    private struct Sample {
        let x, y: Double
        let key: TrailKey
        let index: Int
    }
    private struct Grid {
        let lat, lon, scale: Double
        var cells = [Cell: [Sample]]()
        var counts = [TrailKey: Int]()
        var lengths = [TrailKey: [Difficulty: Double]]()

        init(resort: Resort, map: ResortMap) {
            lat = resort.latitude
            lon = resort.longitude
            scale = 111320 * cos(lat * .pi / 180)
            for run in map.runs { add(run, lift: false) }
            for lift in map.lifts { add(lift, lift: true) }
        }

        mutating func add(_ piste: Piste, lift: Bool) {
            let key = TrailKey(piste.n, lift: lift)
            let c = piste.c
            guard c.count >= 4 else { return }
            var next = 6.0
            for i in stride(from: 2, to: c.count - 1, by: 2) {
                let x = (c[i-1] - lon) * scale, y = (c[i-2] - lat) * 110540
                let dx = (c[i+1] - c[i-1]) * scale, dy = (c[i] - c[i-2]) * 110540
                let length = hypot(dx, dy)
                lengths[key, default: [:]][Difficulty(piste.d), default: 0] += length
                while next < length {
                    let a = x + dx * next / length, b = y + dy * next / length
                    let sample = Sample(x: a, y: b, key: key, index: counts[key, default: 0])
                    cells[Cell(x: Int(floor(a/24)), y: Int(floor(b/24))), default: []].append(sample)
                    counts[key, default: 0] += 1
                    next += 12
                }
                next -= length
            }
        }

        func nearest(x: Double, y: Double, lift: Bool) -> Sample? {
            let cx = Int(floor(x/24)), cy = Int(floor(y/24))
            var best: Sample?
            var distance = Double.infinity, second = Double.infinity
            for i in (cx-1)...(cx+1) {
                for j in (cy-1)...(cy+1) {
                    guard let candidates = cells[Cell(x: i, y: j)] else { continue }
                    for p in candidates where p.key.lift == lift {
                        let d = hypot(x-p.x, y-p.y)
                        if d < distance {
                            if best?.key != p.key { second = distance }
                            best = p
                            distance = d
                        } else if best?.key != p.key { second = min(second, d) }
                    }
                }
            }
            return distance <= 20 && second - distance >= 4 ? best : nil
        }

        func match(_ segment: Segment, points: [TrackPoint], hits: inout [TrailKey: Set<Int>]) {
            var pending = Set<Int>()
            var current: TrailKey?
            for i in (segment.start + 1)...segment.end {
                let a = points[i-1], b = points[i]
                let dt = b.time.timeIntervalSince(a.time)
                let dx = (b.lon-a.lon)*scale, dy = (b.lat-a.lat)*110540
                let length = hypot(dx, dy)
                guard dt > 0, dt <= 15, length <= min(150, dt*50+10) else {
                    pending.removeAll()
                    continue
                }
                let steps = max(1, Int(ceil(length/6)))
                for j in 0..<steps {
                    let t = (Double(j)+0.5)/Double(steps)
                    guard let p = nearest(x: (a.lon-lon)*scale+dx*t, y: (a.lat-lat)*110540+dy*t,
                                          lift: segment.kind == .lift), !p.key.name.isEmpty else { continue }
                    if current != p.key { pending.removeAll(); current = p.key }
                    pending.insert(p.index)
                    // Un simple croisement ne suffit pas. Ne jamais additionner les répétitions.
                    if pending.count == 3 { hits[p.key, default: []].formUnion(pending) }
                    if pending.count > 3 { hits[p.key, default: []].insert(p.index) }
                }
            }
        }
    }

    static func scan(resort: Resort, map: ResortMap, entries: [ArchiveEntry]) throws -> Exploration {
        let grid = Grid(resort: resort, map: map)
        var hits = [TrailKey: Set<Int>]()
        var unreadable = 0
        for entry in entries {
            try Task.checkCancellation()
            guard let session = entry.read() else { unreadable += 1; continue }
            for segment in session.segments where segment.end > segment.start {
                try Task.checkCancellation()
                guard session.points[segment.start...segment.end].contains(where: {
                    resort.contains(lat: $0.lat, lon: $0.lon)
                }) else { continue }
                grid.match(segment, points: session.points, hits: &hits)
            }
        }
        let trails = grid.counts.compactMap { key, count -> Trail? in
            guard !key.name.isEmpty, count >= 3 else { return nil }
            let difficulty = grid.lengths[key]?.max { $0.value < $1.value }?.key ?? .other
            return Trail(key: key, difficulty: difficulty, fraction: Double(hits[key]?.count ?? 0)/Double(count))
        }.sorted { $0.key.name.localizedStandardCompare($1.key.name) == .orderedAscending }
        return Exploration(trails: trails, unreadable: unreadable)
    }
}
