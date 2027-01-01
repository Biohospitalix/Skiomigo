import Foundation

enum SkiCatalogue {
    // Correspondance avec resorts-index, sans dépendance à la station courante.
    static let featured = [
        ("a6e33a705cdc20bf", "Tignes · Val d’Isère"),
        ("91c44085267ba327", "La Plagne · Les Arcs (Paradiski)"),
        ("68b126bc3175516c", "Les Trois Vallées"),
        ("f5fcc0e543cfb0e4", "Le Grand Domaine · Valmorel · Saint-François-Longchamp"),
        ("775634f8f5f5b072", "Les Sybelles")
    ]

    struct Entry: Identifiable {
        let id: Int
        let name: String
        let difficulty: Difficulty
        let course: SkiCourse
        let estimated: Bool
        let sections: [Int]
    }

    private struct Piece {
        var ids: [Int]
        let name: String
        let difficulty: Difficulty
        var points: [TrackPoint]
        var estimated: Bool
    }

    static let profiles: [String: [[Int?]]] = {
        guard let url = Bundle.main.url(forResource: "ski-relief", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [[Int?]]].self, from: data)) ?? [:]
    }()

    private struct Detail: Decodable {
        let source: [Double]
        let samples: [[Double]]
    }

    private static let details: [Detail] = {
        #if os(macOS)
        let url: URL? = URL(fileURLWithPath: "Skiomigo/ski-detail.json")
        #else
        let url = Bundle.main.url(forResource: "ski-detail", withExtension: "json")
        #endif
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Detail].self,from: data)) ?? []
    }()

    static func entries(_ map: ResortMap, heights: [[Int?]]) -> [Entry] {
        let profiled = map.runs.first?.z != nil
        var pieces = [Piece]()
        var junctions = [Int]()
        for (i,p) in map.runs.enumerated() {
            let count = p.c.count/2
            guard count > 1 else { continue }
            let z = heights.count == map.runs.count && heights[i].count == count ? heights[i] : (p.z?.count == count ? p.z! : [])
            var points = [TrackPoint]()
            for j in 0..<count {
                let alt = z.isEmpty ? 0 : Double(z[j] ?? 0)/10
                points.append(TrackPoint(time: .distantPast, lat: p.c[2*j], lon: p.c[2*j+1], alt: alt, speed: 0))
            }
            let estimated = z.isEmpty || z.contains(nil)
            if estimated {
                let known = z.indices.filter { z[$0] != nil }
                for j in points.indices where z.isEmpty || z[j] == nil {
                    if let k = known.min(by: { abs($0-j) < abs($1-j) }) {
                        points[j].alt = points[k].alt
                    }
                }
            }
            // N’appliquer les mesures fines que si le tracé source est inchangé.
            if let detail = details.first(where: { $0.source == p.c }),
               detail.samples.count >= count, detail.samples.allSatisfy({ $0.count == 3 }) {
                points = detail.samples.map {
                    TrackPoint(time: .distantPast,lat: $0[0],lon: $0[1],alt: $0[2]/10,speed: 0)
                }
            }
            let closed = points[0].distance(to: points[points.count-1]) < 0.5
            if closed && count == 2 { junctions.append(i); continue }
            if closed { points = axis(points) }
            guard points.count > 1 else { continue }
            if points[0].alt < points[points.count-1].alt { points.reverse() }
            let name = p.n.trimmingCharacters(in: .whitespacesAndNewlines)
            pieces.append(Piece(ids: [i], name: name, difficulty: Difficulty(p.d), points: points,
                                estimated: estimated || closed))
        }
        // Les jonctions réduites à un point par l’arrondi ne créent pas de
        // piste fictive. Renvoyer le toucher vers la branche nommée attenante.
        for i in junctions {
            let item = map.runs[i]
            let names = item.n.components(separatedBy: ", ")
            if let j = pieces.firstIndex(where: { piece in
                names.contains(piece.name) && piece.points.contains { $0.lat == item.c[0] && $0.lon == item.c[1] }
            }) { pieces[j].ids.append(i) }
        }
        // Réunir les tronçons contigus dans le sens de la descente. Ne pas
        // raccorder les homonymes éloignés ou les branches parallèles.
        var result = [Entry]()
        for (name,group) in Dictionary(grouping: pieces, by: \.name) {
            var pending = group.sorted { $0.points[0].alt < $1.points[0].alt }
            while var piece = pending.popLast() {
                if !name.isEmpty {
                    while let end = piece.points.last {
                        let candidates = pending.indices.filter { j in
                            let next = pending[j].points[0]
                            return next.alt <= end.alt + 6 && end.distance(to: next) <= 16
                        }
                        guard let j = candidates.min(by: { end.distance(to: pending[$0].points[0]) < end.distance(to: pending[$1].points[0]) }) else { break }
                        let next = pending.remove(at: j)
                        piece.ids += next.ids
                        piece.points += next.points
                        piece.estimated = piece.estimated || next.estimated
                    }
                }
                let id = piece.ids[0]
                let label = name.isEmpty ? String(localized: "Tronçon \(id+1)") : name
                guard let course = SkiCourse(track: piece.points, name: label, difficulty: piece.difficulty, profiled: profiled) else { continue }
                result.append(Entry(id: id, name: label, difficulty: piece.difficulty, course: course,
                                    estimated: piece.estimated, sections: piece.ids))
            }
        }
        return result.sorted { a,b in
            let named = !map.runs[a.id].n.isEmpty
            if named != !map.runs[b.id].n.isEmpty { return named }
            if a.name == b.name { return a.course.length > b.course.length }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    // Les polygones OSM représentent une surface. Conserver l'axe médian des
    // deux bords entre point haut et point bas, jamais le tour du périmètre.
    private static func axis(_ ring: [TrackPoint]) -> [TrackPoint] {
        let points = Array(ring.dropLast())
        guard points.count >= 2 else { return [] }
        let top = points.indices.max { points[$0].alt < points[$1].alt }!
        var bottom = points.indices.min { points[$0].alt < points[$1].alt }!
        if points[bottom].alt == points[top].alt {
            bottom = points.indices.max { points[top].distance(to: points[$0]) < points[top].distance(to: points[$1]) }!
        }
        func edge(_ step: Int) -> [TrackPoint] {
            var i = top, result = [points[top]]
            while i != bottom {
                i = (i + step + points.count) % points.count
                result.append(points[i])
            }
            return result
        }
        let left = edge(1), right = edge(-1)
        let count = max(left.count,right.count)-1
        guard count > 0 else { return [] }
        func sample(_ line: [TrackPoint], _ j: Int) -> TrackPoint {
            let position = Double(j*(line.count-1))/Double(count)
            let i = Int(position), t = position-Double(i)
            let a = line[i], b = line[min(i+1,line.count-1)]
            var p = a
            p.lat += t*(b.lat-a.lat)
            p.lon += t*(b.lon-a.lon)
            p.alt += t*(b.alt-a.alt)
            return p
        }
        return (0...count).map { j in
            let a = sample(left,j), b = sample(right,j)
            return TrackPoint(time: .distantPast, lat: (a.lat+b.lat)/2, lon: (a.lon+b.lon)/2,
                              alt: (a.alt+b.alt)/2, speed: 0)
        }
    }
}
