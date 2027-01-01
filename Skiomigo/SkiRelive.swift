import Foundation

/// Une descente enregistrée au GPS, posée sur la piste du jeu.
///
/// L'axe de la descente est la trace lissée, ramenée sur la piste du plan quand elle
/// en est proche. Ce que le lissage enlève reste : ce sont les virages, montrés comme
/// un écart à l'axe. La vitesse affichée est celle de l'enregistrement.
struct SkiRelive {
    struct State { let distance, lane, lateral, turning, speed: Double; let date: Date }
    struct Stretch { let from: Double; let name: String; let difficulty: Difficulty }
    private struct Key { var time, distance, lane, speed: Double; let date: Date }
    private typealias V = SIMD2<Double>

    let course: SkiCourse
    /// Pistes traversées, dans l'ordre.
    let stretches: [Stretch]
    private let keys: [Key]
    /// Durée à vitesse réelle. Les arrêts sont raccourcis.
    var duration: Double { keys[keys.count-1].time }
    var title: String { stretches.max { length($0) < length($1) }?.name ?? "" }

    private func length(_ s: Stretch) -> Double {
        (stretches.first { $0.from > s.from }?.from ?? course.length)-s.from
    }

    init?(points all: [TrackPoint], run: Segment, map: ResortMap?) {
        guard run.kind == .run, run.start >= 0, run.end < all.count, run.end-run.start >= 8 else { return nil }
        // Un trou dans l'enregistrement ne s'invente pas : garder la plus longue partie continue.
        let slice = Array(all[run.start...run.end])
        let parts = OutingReplay.sections(slice) { $1.time.timeIntervalSince($0.time) > 30 || $1.time <= $0.time || $0.distance(to: $1) > 250 }
        func extent(_ r: Range<Int>) -> Double { zip(slice[r],slice[r].dropFirst()).reduce(0) { $0+$1.0.distance(to: $1.1) } }
        guard let range = parts.max(by: { extent($0) < extent($1) }), range.count >= 8 else { return nil }
        let points = Array(slice[range]), origin = points[0]
        let east = 111320*cos(origin.lat * .pi/180), north = 110540.0
        func plane(_ lat: Double, _ lon: Double) -> V { V((lon-origin.lon)*east,(lat-origin.lat)*north) }
        let fixes = points.map { plane($0.lat,$0.lon) }

        // Axe : points espacés de 4 m, sans le tremblement du GPS à l'arrêt.
        var nodes = [fixes[0]]
        for (p,fix) in zip(fixes,points).dropFirst() where fix.speed >= 0.8 && Self.size(p-nodes[nodes.count-1]) > 4 { nodes.append(p) }
        let path = Self.resample(nodes,every: 4)
        guard path.count > 12 else { return nil }
        let flow = Self.smooth(path,radius: 6)
        // Décalage vers l'axe de la piste du plan.
        let low = V(path.map(\.x).min()!-60,path.map(\.y).min()!-60), high = V(path.map(\.x).max()!+60,path.map(\.y).max()!+60)
        let lines = (map?.runs ?? []).compactMap { piste -> (Piste,[V])? in
            let line = piste.coordinates.map { plane($0.latitude,$0.longitude) }
            guard line.count > 1, line.contains(where: { $0.x > low.x && $0.y > low.y && $0.x < high.x && $0.y < high.y }) ||
                    zip(line,line.dropFirst()).contains(where: { min($0.x,$1.x) < high.x && max($0.x,$1.x) > low.x && min($0.y,$1.y) < high.y && max($0.y,$1.y) > low.y }) else { return nil }
            return (piste,line)
        }
        var found = [Int?](), pulls = [V](), last: Int?
        for i in flow.indices {
            let way = Self.unit(flow[min(i+2,flow.count-1)]-flow[max(0,i-2)])
            var best: (score: Double,line: Int,pull: V)?
            for (k,item) in lines.enumerated() {
                guard let pull = Self.pull(flow[i],way,item.1) else { continue }
                // Rester sur la piste en cours plutôt que sauter à sa voisine.
                let score = Self.size(pull)-(k == last ? 12 : 0)
                if score < best?.score ?? .infinity { best = (score,k,pull) }
            }
            last = best?.line
            found.append(last)
            pulls.append(best?.pull ?? .zero)
        }
        let shift = Self.smooth(pulls,radius: 9)
        let axis = Self.smooth(flow.indices.map { flow[$0]+shift[$0] },radius: 3)
        let spine = Self.resample(axis,every: 8)
        guard spine.count > 5 else { return nil }

        // Altitudes du relief du jeu : le baromètre dérive, le terrain non.
        let dem = SkiTerrain(origin)
        let heights = spine.map { p -> Double? in dem.height(p.x,-p.y) }
        let track = spine.indices.map { i -> TrackPoint in
            let near = heights[max(0,i-1)...min(spine.count-1,i+1)].compactMap { $0 }
            let t = Double(i)/Double(spine.count-1)*Double(points.count-1)
            return TrackPoint(time: origin.time,lat: origin.lat+spine[i].y/north,lon: origin.lon+spine[i].x/east,
                              alt: near.isEmpty ? points[Int(t)].alt : near.reduce(0,+)/Double(near.count),speed: 0)
        }
        var names = [Stretch]()
        for (i,k) in found.enumerated() {
            let piste = k.map { lines[$0].0 }, name = piste?.n ?? "", d = Double(i)/Double(found.count-1)
            if names.last?.name != name { names.append(Stretch(from: d,name: name,difficulty: Difficulty(piste?.d))) }
        }
        // Une piste effleurée à un croisement n'est pas une piste descendue.
        names = names.enumerated().filter { i,s in (i+1 < names.count ? names[i+1].from : 1)-s.from > 40/Double(4*found.count) }.map(\.element)
        names = names.reduce(into: []) { list,s in if list.last?.name != s.name { list.append(s) } }
        let main = names.max { a,b in a.name.isEmpty || !b.name.isEmpty && a.difficulty == .other }
        guard let course = SkiCourse(track: track,name: main?.name ?? "",difficulty: main?.difficulty ?? .other,event: .free,kickers: false),
              course.vertices.count == spine.count, course.length > 40 else { return nil }
        self.course = course
        stretches = names.enumerated().map { i,s in Stretch(from: i == 0 ? 0 : s.from*course.length,name: s.name,difficulty: s.difficulty) }

        // Chaque relevé retrouve sa place le long de l'axe, sans jamais reculer.
        var marks = [0.0]
        for (a,b) in zip(axis,axis.dropFirst()) { marks.append(marks[marks.count-1]+Self.size(b-a)) }
        var at = 0, along = [Double](), side = [Double]()
        for p in fixes {
            var best = (gap: Double.infinity,node: at,share: 0.0)
            for k in max(0,at-3)..<min(flow.count-1,at+70) {
                let a = flow[k], b = flow[k+1]-a, t = max(0,min(1,Self.dot(p-a,b)/max(0.01,Self.dot(b,b))))
                // Préférer l'endroit attendu quand la trace se croise.
                let gap = Self.size(p-a-b*t)+0.02*Double(abs(k-at))
                if gap < best.gap { best = (gap,k,t) }
            }
            at = best.node
            let way = Self.unit(flow[min(at+3,flow.count-1)]-flow[max(0,at-2)]), right = V(way.y,-way.x)
            let foot = flow[at]+(flow[at+1]-flow[at])*best.share
            let turn = max(-6.5,min(6.5,Self.dot(p-foot,right)))
            let drift = max(-3,min(3,-Self.dot(shift[at],right)))
            side.append(max(-0.9,min(0.9,(turn+drift)/9)))
            // De l'axe lissé aux sommets de la course, dans les mêmes proportions.
            let reach = marks[at]+(marks[at+1]-marks[at])*best.share
            let place = reach/marks[marks.count-1]*Double(spine.count-1), i = min(spine.count-2,Int(place))
            let v = course.vertices
            along.append(max(along.last ?? 0,v[i].distance+(v[i+1].distance-v[i].distance)*(place-Double(i))))
        }
        // À l'arrêt, le GPS tremble mais le skieur ne bouge pas.
        var i = 0
        while i < points.count {
            var end = i
            while end+1 < points.count, points[i].speed < 0.8, points[end+1].speed < 0.8 { end += 1 }
            if end > i {
                let middle = side[i...end].reduce(0,+)/Double(end-i+1), place = along[i...end].reduce(0,+)/Double(end-i+1)
                for k in i...end { side[k] = middle; along[k] = place }
            }
            i = end+1
        }
        // La vitesse du GPS est plus régulière que ses positions : elle donne le
        // rythme, les positions corrigent la dérive.
        let clock = points.map { $0.time.timeIntervalSince(origin.time) }
        var pace = [0.0]
        for i in 1..<points.count { pace.append(pace[i-1]+(points[i].speed+points[i-1].speed)/2*(clock[i]-clock[i-1])) }
        let error = along.indices.map { along[$0]-pace[$0] }
        var film = [0.0]
        for i in 1..<points.count {
            let still = points[i].speed < 0.8 && points[i-1].speed < 0.8
            film.append(film[i-1]+(clock[i]-clock[i-1])*(still ? 0.1 : 1))
        }
        var list = [Key]()
        for i in points.indices {
            var sum = 0.0, weight = 0.0, line = 0.0, lines = 0.0
            for k in max(0,i-12)...min(points.count-1,i+12) {
                let gap = film[k]-film[i], w = exp(-gap*gap/18), fine = exp(-gap*gap/0.9)
                sum += w*error[k]; weight += w
                line += fine*side[k]; lines += fine
            }
            let d = min(course.length,max(list.last?.distance ?? 0,pace[i]+sum/weight))
            list.append(Key(time: film[i],distance: d,lane: line/lines,speed: points[i].speed,date: points[i].time))
        }
        keys = list
    }

    /// État à cet instant du film, en secondes.
    func state(at time: Double) -> State {
        let time = max(0,min(duration,time))
        let i = min(keys.count-2,OutingReplay.index(keys,at: time,timestamp: { $0.time }) ?? 0)
        let a = keys[i], b = keys[i+1], span = max(0.001,b.time-a.time), t = (time-a.time)/span
        func rate(_ k: Int, _ value: (Key) -> Double) -> Double {
            let p = keys[max(0,k-1)], n = keys[min(keys.count-1,k+1)]
            return (value(n)-value(p))/max(0.001,n.time-p.time)
        }
        // Hermite : position, vitesse et accélération continues à l'œil.
        func curve(_ value: (Key) -> Double, limit: Bool) -> (Double,Double,Double) {
            let y0 = value(a), y1 = value(b), chord = (y1-y0)/span
            var m0 = rate(i,value), m1 = rate(i+1,value)
            // Le skieur ne recule jamais entre deux relevés.
            if limit { m0 = max(0,min(m0,3*chord)); m1 = max(0,min(m1,3*chord)) }
            let c = 3*chord-2*m0-m1, e = m0+m1-2*chord
            return (y0+span*t*(m0+t*(c+t*e)),m0+t*(2*c+3*t*e),(2*c+6*t*e)/span)
        }
        let d = curve(\.distance,limit: true), x = curve(\.lane,limit: false)
        return State(distance: d.0,lane: x.0,lateral: x.1,turning: x.2,speed: a.speed+(b.speed-a.speed)*t,
                     date: a.date.addingTimeInterval(b.date.timeIntervalSince(a.date)*t))
    }

    func round(at time: Double, style: SkiStyle, playing: Bool) -> SkiRound {
        let s = state(at: time)
        var round = SkiRound()
        round.avatar = style
        round.event = .free
        round.show(course,distance: s.distance,lane: s.lane,lateral: s.lateral,turning: s.turning,speed: s.speed,at: time,playing: playing)
        return round
    }

    func stretch(at distance: Double) -> Stretch? { stretches.last { $0.from <= distance } }

    /// Passage le plus rapide de cette durée.
    func highlight(_ seconds: Double) -> Double {
        var best = (speed: -1.0,start: 0.0)
        for start in stride(from: 0,through: max(0,duration-seconds),by: 1) {
            let speed = stride(from: 0,to: min(seconds,duration),by: 1).reduce(0) { $0+state(at: start+$1).speed }
            if speed > best.speed+0.01 { best = (speed,start) }
        }
        return best.start
    }

    private static func dot(_ a: V, _ b: V) -> Double { a.x*b.x+a.y*b.y }
    private static func size(_ v: V) -> Double { (v.x*v.x+v.y*v.y).squareRoot() }
    private static func unit(_ v: V) -> V { let s = size(v); return s > 0.001 ? v/s : V(0,1) }

    /// Écart vers le tracé le plus proche à moins de 40 m, s'il va dans le même sens.
    private static func pull(_ p: V, _ way: V, _ line: [V]) -> V? {
        var best = 40.0, result: V?
        for i in 1..<line.count {
            let a = line[i-1], b = line[i]-a
            let t = max(0,min(1,dot(p-a,b)/max(0.01,dot(b,b)))), gap = a+b*t-p
            guard size(gap) < best, abs(dot(unit(b),way)) > 0.6 else { continue }
            best = size(gap)
            // En travers seulement : au bout d'une piste, ne pas tirer en arrière.
            let right = V(way.y,-way.x)
            result = right*dot(gap,right)
        }
        return result
    }

    private static func resample(_ line: [V], every step: Double) -> [V] {
        var total = 0.0, marks = [0.0]
        for (a,b) in zip(line,line.dropFirst()) { total += size(b-a); marks.append(total) }
        guard total > step else { return line }
        let n = max(1,Int((total/step).rounded())), gap = total/Double(n)
        var k = 0
        return (0...n).map { i in
            let d = Double(i)*gap
            while k < line.count-2 && marks[k+1] < d { k += 1 }
            let span = marks[k+1]-marks[k]
            return line[k]+(line[k+1]-line[k])*(span > 0 ? min(1,(d-marks[k])/span) : 0)
        }
    }

    /// Lissage gaussien. Les bouts sont prolongés par symétrie pour ne pas raccourcir.
    private static func smooth(_ line: [V], radius: Double) -> [V] {
        let reach = Int(radius*2.5), n = line.count
        func at(_ i: Int) -> V {
            i < 0 ? line[0]*2-line[min(n-1,-i)] : i >= n ? line[n-1]*2-line[max(0,2*n-2-i)] : line[i]
        }
        return line.indices.map { i in
            var sum = V.zero, weight = 0.0
            for k in -reach...reach {
                let w = exp(-Double(k*k)/(2*radius*radius))
                sum += at(i+k)*w; weight += w
            }
            return sum/weight
        }
    }
}
