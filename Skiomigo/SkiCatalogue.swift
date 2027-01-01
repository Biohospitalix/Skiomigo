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
        var named = true
        var powder: Bool { course.powder }
        var detailed = false

        /// Intérêt pour une course : du dénivelé, et une pente qui fait skier.
        /// Au-delà de 32 %, la pente n'ajoute plus rien. Un relief mesuré finement
        /// rend la descente plus vivante.
        var appeal: Double { course.drop*min(1.6,course.drop/max(1,course.length)/0.2)*(detailed ? 1.3 : 1) }
        /// Une piste vaut la descente si elle plonge sans replat ni remontée et
        /// dure plus de 45 s. Le moteur donne un temps parfait : un bon joueur met
        /// environ un cinquième de plus.
        /// Un plat court reste admis au départ, où l'élan suffit, et à l'arrivée.
        var worth: Bool {
            guard named, !Self.circuits.contains(where: key.contains), course.length >= 450, course.drop >= 120, course.drop/course.length >= (detailed ? 0.18 : 0.20) else { return false }
            // Le départ doit plonger vite : 9 % au moins sur les 240 premiers mètres.
            guard course.point(at: 0).altitude-course.point(at: 240).altitude >= 240*0.09 else { return false }
            let step = 40.0, edge = 120.0
            var run = 0.0
            for i in 0..<Int(course.length/step) {
                let d = Double(i)*step
                let slope = (course.point(at: d).altitude-course.point(at: d+step).altitude)/step
                run = slope < 0.08 ? run+step : 0
                if detailed {
                    // Un profil fin montre de courts replats que l'ancien cachait.
                    if slope < -0.02 || run > edge { return false }
                    continue
                }
                let inside = d >= edge && d+step <= course.length-edge
                if inside && (run > step || slope < 0.02) || run > edge { return false }
            }
            return lasting
        }
        /// Circuits de remontée en remontée, qui ne sont pas des pistes.
        private static let circuits = ["sellaronda","runde","the challenge","giro delle","grande guerra","skitour","ski tour","ski safari"]
        private var lasting: Bool { SkiMedal.reference(for: course.staged(course.best(.giant))).time*1.2 > 45 }
        /// Nom sans article, pour ne pas proposer deux fois la même piste.
        var key: String {
            let plain = name.folding(options: [.caseInsensitive,.diacriticInsensitive],locale: nil).replacingOccurrences(of: "’",with: "'")
            for article in ["les ","le ","la ","l'"] where plain.hasPrefix(article) { return String(plain.dropFirst(article.count)) }
            return plain
        }
    }

    /// Pistes mythiques, gardées même avec un replat comme la Sarenne.
    static let iconic: Set<String> = [
        "sarenne","face de bellevarde","aiguille rouge","grand couloir","eclipse","combe de caron","roc de fer",
        "kandahar superieur la cassure","chavanette (le mur suisse), schweizer wand","emile allais","luc alphand","tunnel","plan corbe"
    ]

    /// Nombre de pistes proposées : deux ou trois dans une petite station, six
    /// dans une grosse, jusqu'à trente-deux dans un domaine qui en relie plusieurs.
    /// Mieux vaut peu de pistes, mais de vraies descentes.
    static func quota(_ names: Int) -> Int {
        names >= 110 ? min(32,names/5) : names >= 45 ? 6 : names >= 20 ? 3 : 2
    }

    /// Les pistes qui valent le plus une course, la meilleure en premier.
    /// Les mythiques passent d'abord. Une station sans piste intéressante n'en
    /// propose aucune.
    static func main(_ entries: [Entry], spare: Int = 1) -> [Entry] {
        var names = Set<String>(), result = [Entry]()
        let most = spare*quota(Set(entries.filter(\.named).map(\.key)).count)
        // Un « Tunnel » vert de débutants n'est pas celui de l'Alpe d'Huez.
        let legends = entries.filter { iconic.contains($0.key) && ($0.key != "tunnel" || $0.difficulty == .advanced) && $0.course.length >= 600 && $0.course.drop >= 150 }
            .sorted { $0.course.length > $1.course.length }
        for entry in legends where names.insert(entry.key).inserted && result.count < most { result.append(entry) }
        for entry in entries.sorted(by: { ($0.appeal,$1.id) > ($1.appeal,$0.id) }) where result.count < most && !names.contains(entry.key) {
            guard entry.worth else { continue }
            names.insert(entry.key)
            result.append(entry)
        }
        return result.sorted { ($0.appeal,$1.id) > ($1.appeal,$0.id) }
    }

    private struct Piece {
        var ids: [Int]
        let name: String
        let difficulty: Difficulty
        var points: [TrackPoint]
        var estimated: Bool
        var detailed = false
        var powder = false
    }

    /// Pistes jamais damées d'après un skieur du domaine. Le plan ne donne pas
    /// le damage : il ne signale que les itinéraires « freeride ».
    private static let ungroomed: [(name: String,lat: ClosedRange<Double>,lon: ClosedRange<Double>)] = [
        ("Perrons Haut",45.20...45.23,6.17...6.23),
        ("Perrons Bas",45.20...45.23,6.17...6.23)
    ]
    private static func deep(_ name: String, _ raw: String?, _ p: TrackPoint) -> Bool {
        raw == "freeride" || ungroomed.contains { $0.name == name && $0.lat.contains(p.lat) && $0.lon.contains(p.lon) }
    }

    /// Un crochet final de quelques mètres, souvent la jonction avec une autre
    /// piste, ferait finir la course contre un filet. Terminer juste avant.
    static func unhooked(_ points: [TrackPoint]) -> [TrackPoint] {
        guard points.count > 3, let last = points.last else { return points }
        func bearing(_ a: TrackPoint, _ b: TrackPoint) -> Double {
            atan2((b.lon-a.lon)*cos(a.lat * .pi/180)*111320,(b.lat-a.lat)*110540)
        }
        var tail = 0.0, j = points.count-2
        while j > 1 {
            tail += points[j].distance(to: points[j+1])
            guard tail <= 70 else { break }
            var i = j-1, back = points[j].distance(to: points[i])
            while i > 0, back < 30 { back += points[i].distance(to: points[i-1]); i -= 1 }
            let turn = bearing(points[j],last)-bearing(points[i],points[j])
            if abs(atan2(sin(turn),cos(turn))) > 1.05 { return Array(points[...j]) }
            j -= 1
        }
        return points
    }

    /// Un départ plat oblige à pousser sur les bâtons. Partir plus bas, là où la
    /// pente s'installe : 12 % sur 60 m et 10 % sur 240 m, moins sur une piste
    /// douce. Jamais plus de la moitié du parcours, et il doit en rester 300 m.
    static func launched(_ points: [TrackPoint]) -> [TrackPoint] {
        guard points.count > 2 else { return points }
        var marks = [0.0]
        for i in points.indices.dropFirst() { marks.append(marks[i-1]+points[i-1].distance(to: points[i])) }
        let total = marks[marks.count-1]
        guard total > 400 else { return points }
        func at(_ d: Double) -> (index: Int,point: TrackPoint) {
            var low = 0, high = marks.count-1
            while high-low > 1 { let m = (low+high)/2; if marks[m] <= d { low = m } else { high = m } }
            let t = max(0,min(1,(d-marks[low])/max(0.01,marks[high]-marks[low])))
            var p = points[low]
            p.lat += t*(points[high].lat-p.lat); p.lon += t*(points[high].lon-p.lon); p.alt += t*(points[high].alt-p.alt)
            return (high,p)
        }
        let ease = min(1,max(0,points[0].alt-points[points.count-1].alt)/total*0.8/0.12)
        for d in stride(from: 0,through: min(total/2,total-300),by: 10) {
            let here = at(d).point.alt
            guard (here-at(d+60).point.alt)/60 >= 0.12*ease, (here-at(d+240).point.alt)/240 >= 0.10*ease else { continue }
            guard d > 0 else { return points }
            let start = at(d)
            return [start.point]+points[start.index...].drop { start.point.distance(to: $0) < 0.5 }
        }
        return points
    }

    static let profiles: [String: [[Int?]]] = {
        guard let url = Bundle.main.url(forResource: "ski-relief", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [[Int?]]].self, from: data)) ?? [:]
    }()

    /// Profils fins, à pas maximal de 5 m, des pistes proposées dans le jeu.
    /// Les points se recalculent depuis le tracé : seules les altitudes sont
    /// stockées, en écarts d'un octet. Voir Tools/build_ski_detail.py.
    private typealias Profiles = (data: [UInt8],index: [UInt64: Range<Int>])
    private static let details = measures("ski-detail")
    /// Les autres pistes nommées, trouvées par la recherche ou damées. Même
    /// finesse, sans effet sur la sélection.
    private static let others = measures("ski-profiles")
    private static func measures(_ file: String) -> Profiles {
        #if os(macOS)
        let url: URL? = URL(fileURLWithPath: "Skiomigo/\(file).bin")
        #else
        let url = Bundle.main.url(forResource: file, withExtension: "bin")
        #endif
        guard let url, let data = try? Data(contentsOf: url), data.prefix(4) == Data("SD01".utf8) else { return ([],[:]) }
        let bytes = [UInt8](data)
        var index = [UInt64: Range<Int>](), i = 4
        while i+12 <= bytes.count {
            let key = (0..<8).reduce(UInt64(0)) { $0 | UInt64(bytes[i+$1]) << (8*UInt64($1)) }
            let count = Int(bytes[i+8])+256*Int(bytes[i+9])
            let end = i+12+max(0,count-1)
            guard end <= bytes.count else { break }
            index[key] = i+8..<end
            i = end
        }
        return (bytes,index)
    }

    /// Empreinte du tracé source. S'il change, le profil fin est ignoré.
    private static func signature(_ c: [Double]) -> UInt64 {
        c.reduce(14695981039346656037) { ($0 ^ UInt64(bitPattern: Int64(($1*100000).rounded()))) &* 1099511628211 }
    }

    private static func detail(_ c: [Double], in details: Profiles) -> [TrackPoint]? {
        guard !details.data.isEmpty, let range = details.index[signature(c)] else { return nil }
        let bytes = details.data, count = Int(bytes[range.lowerBound])+256*Int(bytes[range.lowerBound+1])
        var z = Int(bytes[range.lowerBound+2])+256*Int(bytes[range.lowerBound+3]), next = range.lowerBound+4
        var points = [TrackPoint(time: .distantPast,lat: c[0],lon: c[1],alt: Double(z)/10,speed: 0)]
        points.reserveCapacity(count)
        for k in stride(from: 0,to: c.count-3,by: 2) {
            let x = c[k], y = c[k+1], a = c[k+2], b = c[k+3]
            let n = Int(ceil(hypot((x-a)*110540,(y-b)*111320*cos(x * .pi/180))/5))
            guard n > 0 else { continue }
            for i in 1...n {
                guard next < range.upperBound else { return nil }
                z += Int(Int8(bitPattern: bytes[next])); next += 1
                let t = Double(i)/Double(n)
                points.append(TrackPoint(time: .distantPast,lat: x+(a-x)*t,lon: y+(b-y)*t,alt: Double(z)/10,speed: 0))
            }
        }
        return next == range.upperBound && points.count == count ? points : nil
    }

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
            var fine = false
            if let measured = detail(p.c,in: details) {
                points = measured
                fine = true
            } else if p.c[0] != p.c[2*count-2] || p.c[1] != p.c[2*count-1], let measured = detail(p.c,in: others) {
                // Une surface fermée garde son contour : son axe en est déduit.
                points = measured
            }
            let closed = points[0].distance(to: points[points.count-1]) < 0.5
            if closed && count == 2 { junctions.append(i); continue }
            if closed { points = axis(points) }
            guard points.count > 1 else { continue }
            if points[0].alt < points[points.count-1].alt { points.reverse() }
            let name = p.n.trimmingCharacters(in: .whitespacesAndNewlines)
            pieces.append(Piece(ids: [i], name: name, difficulty: Difficulty(p.d), points: points,
                                estimated: estimated || closed, detailed: fine, powder: deep(name,p.d,points[0])))
        }
        // Les jonctions réduites à un point par l’arrondi ne créent pas de
        // piste fictive. Renvoyer le toucher vers la branche nommée attenante.
        for i in junctions {
            let item = map.runs[i]
            let names = item.n.components(separatedBy: ", ")
            if let j = pieces.firstIndex(where: { piece in
                names.contains(piece.name) && piece.points.contains { abs($0.lat-item.c[0]) < 1e-7 && abs($0.lon-item.c[1]) < 1e-7 }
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
                piece.points = launched(unhooked(piece.points))
                let id = piece.ids[0]
                let label = name.isEmpty ? String(localized: "Tronçon \(id+1)") : name
                guard let course = SkiCourse(track: piece.points, name: label, difficulty: piece.difficulty, profiled: profiled, powder: piece.powder) else { continue }
                result.append(Entry(id: id, name: label, difficulty: piece.difficulty, course: course,
                                    estimated: piece.estimated, sections: piece.ids, named: !name.isEmpty, detailed: piece.detailed))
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
