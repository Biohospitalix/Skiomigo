import Foundation
import simd

/// Mode dameuse : pistes du domaine, neige, engin et surface travaillée. Aucun
/// dessin ici, pour tester les calculs sur le Mac. Mètres locaux : X vers
/// l'est, Z vers le sud, comme dans le décor.

/// État du domaine au début du travail.
enum GroomScene: String, CaseIterable, Codable, Sendable {
    /// Il a beaucoup neigé : tout est sous la poudreuse.
    case powder
    /// Fin de journée : les skieurs ont creusé des bosses sur les pistes.
    case bumps
}

/// Toutes les pistes du domaine, pour savoir laquelle est sous l'engin.
final class GroomPlan: @unchecked Sendable {
    struct Run: Sendable {
        let name: String
        let difficulty: Difficulty
        /// Demi-largeur à damer.
        let half: Float
        let line: [SIMD2<Float>]
        /// Distance depuis le départ de la ligne, à chaque point.
        let marks: [Float]
        var length: Float { marks[marks.count-1] }
        /// Cases de 4 m de long sur 2 m de large.
        var rows: Int { max(1,Int((length/4).rounded(.up))) }
        var columns: Int { Int(half) }
        var cells: Int { rows*columns }
        func at(_ d: Float) -> (point: SIMD2<Float>,way: SIMD2<Float>) {
            var low = 0, high = marks.count-1
            while high-low > 1 { let m = (low+high)/2; if marks[m] <= d { low = m } else { high = m } }
            let gap = line[high]-line[low], t = max(0,min(1,(d-marks[low])/max(0.01,marks[high]-marks[low])))
            return (line[low]+gap*t,simd_normalize(gap))
        }
    }
    struct Near: Sendable {
        let run: Int
        /// Le long de la ligne, puis en travers, droite positive.
        let along, side: Float
        let center: SIMD2<Float>
        var distance: Float { abs(reach) }
        fileprivate let reach: Float
    }

    let latitude, longitude, scale: Double
    let runs: [Run]
    let low, high: SIMD2<Float>
    private var grid = [SIMD2<Int32>: [(run: Int32,index: Int32)]]()
    private static let cell: Float = 40

    init?(_ map: ResortMap) {
        let source = map.runs.filter { $0.c.count > 3 }
        guard let first = source.max(by: { $0.c.count < $1.c.count }) else { return nil }
        latitude = first.c[0]; longitude = first.c[1]
        scale = 111320*cos(first.c[0] * .pi/180)
        var list = [Run]()
        for piste in source {
            var line = [SIMD2<Float>](), marks = [Float(0)]
            for k in stride(from: 0,to: piste.c.count-1,by: 2) {
                let p = SIMD2(Float((piste.c[k+1]-longitude)*scale),Float((latitude-piste.c[k])*110540))
                if let last = line.last {
                    guard simd_distance(last,p) > 0.5 else { continue }
                    marks.append(marks[marks.count-1]+simd_distance(last,p))
                }
                line.append(p)
            }
            guard line.count > 1 else { continue }
            // Une surface fermée n'a pas d'axe : suivre son contour ferait tourner en rond.
            if simd_distance(line[0],line[line.count-1]) < 2 { continue }
            let level = Difficulty(piste.d)
            // Trois ou quatre passages suffisent, un peu moins que la vraie largeur.
            let half: Float = switch level { case .novice, .easy: 11; case .intermediate: 10; case .advanced: 8.5; case .other: 6 }
            list.append(Run(name: piste.n.trimmingCharacters(in: .whitespacesAndNewlines),difficulty: level,half: half,line: line,marks: marks))
        }
        guard !list.isEmpty else { return nil }
        runs = list
        var lowest = SIMD2<Float>(repeating: .infinity), highest = -lowest
        for (r,run) in list.enumerated() {
            for i in 1..<run.line.count {
                let a = run.line[i-1], b = run.line[i]
                lowest = simd_min(lowest,simd_min(a,b)); highest = simd_max(highest,simd_max(a,b))
                // Chaque segment est rangé dans les mailles à moins de 40 m de lui.
                let from = simd_min(a,b)-Self.cell, to = simd_max(a,b)+Self.cell
                let i0 = Self.key(from), i1 = Self.key(to)
                for x in i0.x...i1.x { for z in i0.y...i1.y {
                    let middle = (SIMD2(Float(x),Float(z))+0.5)*Self.cell
                    if Self.project(middle,a,b).distance < Self.cell*1.75 { grid[[x,z],default: []].append((Int32(r),Int32(i))) }
                } }
            }
        }
        low = lowest; high = highest
    }

    private static func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { [Int32(floor(p.x/cell)),Int32(floor(p.y/cell))] }
    private static func project(_ p: SIMD2<Float>,_ a: SIMD2<Float>,_ b: SIMD2<Float>) -> (t: Float,point: SIMD2<Float>,distance: Float) {
        let way = b-a, t = max(0,min(1,simd_dot(p-a,way)/max(0.0001,simd_length_squared(way)))), c = a+way*t
        return (t,c,simd_distance(c,p))
    }

    /// Piste la plus proche à moins de 40 m, en comptant sa largeur : au milieu
    /// d'une large bleue, la noire voisine ne prend pas la place.
    func nearest(_ p: SIMD2<Float>) -> Near? {
        guard let list = grid[Self.key(p)] else { return nil }
        var best: Near?, score = Float.infinity
        for (r,i) in list {
            let run = runs[Int(r)], a = run.line[Int(i)-1], b = run.line[Int(i)]
            let (t,c,d) = Self.project(p,a,b)
            guard d < Self.cell, d-run.half*0.25 < score else { continue }
            score = d-run.half*0.25
            let way = simd_normalize(b-a), off = p-c
            best = Near(run: Int(r),along: run.marks[Int(i)-1]+t*simd_distance(a,b),side: off.x * -way.y+off.y*way.x,center: c,reach: d)
        }
        return best
    }

    func coordinate(_ p: SIMD2<Float>) -> (lat: Double,lon: Double) { (latitude-Double(p.y)/110540,longitude+Double(p.x)/scale) }
}

/// Neige travaillée, à un mètre près. 0 : intacte. 255 : parfaitement damée.
struct GroomField: Sendable {
    private(set) var tiles = [SIMD2<Int32>: [UInt8]]()
    static let side = 32

    static func key(_ x: Int,_ z: Int) -> SIMD2<Int32> { [Int32(x >> 5),Int32(z >> 5)] }
    subscript(x: Int,z: Int) -> Float { Float(tiles[Self.key(x,z)]?[(z & 31)*32+(x & 31)] ?? 0)/255 }

    /// Interpolé entre les quatre points voisins.
    func value(_ p: SIMD2<Float>) -> Float {
        let x = floor(p.x), z = floor(p.y), t = p.x-x, s = p.y-z, i = Int(x), j = Int(z)
        return (self[i,j]*(1-t)+self[i+1,j]*t)*(1-s)+(self[i,j+1]*(1-t)+self[i+1,j+1]*t)*s
    }

    /// Passage de la fraise : bande de `half` mètres de part et d'autre, sur un
    /// pas d'avancée. Renvoie les carreaux modifiés.
    mutating func stamp(_ center: SIMD2<Float>, heading: SIMD2<Float>, half: Float, depth: Float, quality: Float) -> Set<SIMD2<Int32>> {
        let right = SIMD2(-heading.y,heading.x), reach = abs(right)*half+abs(heading)*depth
        var touched = Set<SIMD2<Int32>>()
        for x in Int(floor(center.x-reach.x))...Int(ceil(center.x+reach.x)) {
            for z in Int(floor(center.y-reach.y))...Int(ceil(center.y+reach.y)) {
                let off = SIMD2(Float(x),Float(z))-center
                guard abs(simd_dot(off,right)) <= half, abs(simd_dot(off,heading)) <= depth else { continue }
                let key = Self.key(x,z), i = (z & 31)*32+(x & 31)
                var tile = tiles.removeValue(forKey: key) ?? [UInt8](repeating: 0,count: 1024)
                let old = Float(tile[i])/255, new = UInt8(min(255,max(old,quality)*255))
                if new > tile[i] { tile[i] = new; touched.insert(key) }
                tiles[key] = tile
            }
        }
        return touched
    }
}

/// Sol et neige. Une instance par fil : elle garde ses altitudes en mémoire.
final class GroomGround {
    let plan: GroomPlan
    let scene: GroomScene
    let dem: SkiTerrain
    private var lattice = [SIMD2<Int32>: [Float]]()
    /// Pas des altitudes lues, puis lissées par une courbe sans cassure.
    static let pitch: Float = 10

    init(_ plan: GroomPlan, _ scene: GroomScene) {
        self.plan = plan; self.scene = scene
        dem = SkiTerrain(TrackPoint(time: .distantPast,lat: plan.latitude,lon: plan.longitude,alt: 0,speed: 0))
    }

    private func node(_ i: Int,_ j: Int) -> Float {
        let key = SIMD2(Int32(i >> 4),Int32(j >> 4))
        if let tile = lattice[key] { return tile[(j & 15)*16+(i & 15)] }
        var tile = [Float](repeating: 0,count: 256)
        for k in 0..<256 {
            let x = (Int(key.x)*16+(k & 15)), z = (Int(key.y)*16+(k >> 4))
            tile[k] = Float(dem.height(Double(x)*Double(Self.pitch),Double(z)*Double(Self.pitch)) ?? 0)
        }
        if lattice.count > 3000 { lattice.removeAll() }
        lattice[key] = tile
        return tile[(j & 15)*16+(i & 15)]
    }

    /// Altitude réelle du versant, en mètres. Spline cubique : pente continue.
    func natural(_ p: SIMD2<Float>) -> Float {
        let q = p/Self.pitch, x = floor(q.x), z = floor(q.y), i = Int(x), j = Int(z)
        func weights(_ t: Float) -> SIMD4<Float> {
            let u = 1-t, a = u*u*u, d = t*t*t
            let b = 3*t*t*t-6*t*t+4, c = -3*t*t*t+3*t*t+3*t+1
            return SIMD4(a,b,c,d)/6
        }
        let u = weights(q.x-x), v = weights(q.y-z)
        var sum: Float = 0
        for b in 0..<4 {
            var row: Float = 0
            for a in 0..<4 { row += u[a]*node(i+a-1,j+b-1) }
            sum += row*v[b]
        }
        return sum
    }

    static func smooth(_ a: Float,_ b: Float,_ x: Float) -> Float { let t = max(0,min(1,(x-a)/(b-a))); return t*t*(3-2*t) }

    /// Sol sous la neige. Une piste est terrassée : son dévers est adouci, sa
    /// pente reste la vraie.
    func bench(_ p: SIMD2<Float>, _ near: GroomPlan.Near?) -> Float {
        let y = natural(p)
        guard let near else { return y }
        let half = plan.runs[near.run].half, w = 1-Self.smooth(half,half+14,near.distance)
        guard w > 0 else { return y }
        let middle = natural(near.center), flat = middle+(y-middle)*0.5
        return y+(flat-y)*w
    }

    /// Hasard stable et continu, entre -1 et 1.
    static func noise(_ p: SIMD2<Float>) -> Float {
        let i = floor(p), f = p-i, u = f*f*(3-2*f)
        func hash(_ x: Float,_ z: Float) -> Float {
            var h = UInt32(bitPattern: Int32(x))&*374761393 &+ UInt32(bitPattern: Int32(z))&*668265263
            h = (h ^ (h >> 13))&*1274126177
            return Float((h ^ (h >> 16)) & 65535)/32767.5-1
        }
        let a = hash(i.x,i.y), b = hash(i.x+1,i.y), c = hash(i.x,i.y+1), d = hash(i.x+1,i.y+1)
        return (a+(b-a)*u.x)*(1-u.y)+(c+(d-c)*u.x)*u.y
    }

    /// Épaisseur de neige intacte au-dessus du sol.
    func raw(_ p: SIMD2<Float>, _ near: GroomPlan.Near?) -> Float {
        switch scene {
        case .powder:
            return 0.55+0.1*Self.noise(p/23)+0.05*Self.noise(p/6.5)
        case .bumps:
            let base: Float = 0.36+0.05*Self.noise(p/17)
            guard let near else { return base }
            let run = plan.runs[near.run], edge = 1-Self.smooth(run.half-3,run.half+1,near.distance)
            guard edge > 0 else { return base }
            // Les bosses grossissent avec la pente et vers le milieu de la piste.
            let (_,way) = run.at(near.along)
            let fall = abs(natural(near.center+way*12)-natural(near.center-way*12))/24
            let size = (0.48+0.55*Self.smooth(0.1,0.42,fall))*(0.75+0.25*Self.noise(p/31))
            // Rangées en quinconce, déformées : aucune ligne droite.
            let u = near.along/5.4+0.34*Self.noise(p/7), v = near.side/4.3+0.34*Self.noise(p/8+40)
            let crest = 0.5+0.5*cos(2 * .pi*u)*cos(2 * .pi*v)
            return base+edge*(size*(crest*crest*(1.6-0.6*crest)-0.35)+0.05*Self.noise(p/1.7))
        }
    }

    /// Surface visible, neige comprise.
    func surface(_ p: SIMD2<Float>, _ field: GroomField) -> Float {
        let near = plan.nearest(p), done = field.value(p), floor = bench(p,near)
        return floor+(done >= 0.999 ? Self.packed : raw(p,near)*(1-done)+Self.packed*done)
    }
    static let packed: Float = 0.06
}

/// Engin de damage : lame devant, fraise et peigne derrière.
struct Groomer: Sendable {
    static let width: Float = 5.6
    static let length: Float = 8.6
    /// Distance de l'axe de l'engin à la fraise, vers l'arrière.
    static let tail: Float = 4.5
    /// Au-delà, la fraise saute et la neige reste grossière. 18 km/h, un peu
    /// plus vite qu'en vrai pour finir une piste en quelques minutes.
    static let best: Float = 5

    var place: SIMD2<Float>
    /// Cap en radians : 0 vers le nord, positif vers l'est.
    var heading: Float
    var speed: Float = 0
    /// Levier, de -1 (recul) à 1 (plein avant), et direction de -1 à 1.
    var lever: Float = 0
    var steer: Float = 0
    /// Fraise abaissée.
    var tiller = true
    private(set) var turning: Float = 0
    /// Pente dans l'axe, positive en montée, et dévers, positif à droite en bas.
    private(set) var grade: Float = 0, cross: Float = 0
    /// Les chenilles n'accrochent plus.
    private(set) var slipping = false
    /// Choc récent, pour le son et la vibration.
    private(set) var hit = false

    init(place: SIMD2<Float>, heading: Float) { self.place = place; self.heading = heading }

    var way: SIMD2<Float> { [sin(heading),-cos(heading)] }
    var right: SIMD2<Float> { [cos(heading),sin(heading)] }
    var comb: SIMD2<Float> { place-way*Self.tail }
    var working: Bool { tiller && speed > 0.25 }
    /// Qualité du damage à cette vitesse, de 0 à 1.
    var quality: Float { max(0.35,min(1,1-(speed-Self.best)*0.22)) }

    /// Vitesse permise par la pente, en m/s. La chenille peine en montée.
    static func limit(grade: Float, lever: Float, tiller: Bool) -> Float {
        if lever < 0 { return lever*2.6*max(0.35,1-max(0,-grade)*1.1) }
        let most: Float = tiller ? 6.8 : 9
        return lever*most*max(0.16,1-max(0,grade)*1.25)
    }

    mutating func update(_ dt: Float, ground: GroomGround, obstacles: [SIMD3<Float>]) {
        let dt = min(0.05,max(0,dt))
        guard dt > 0 else { return }
        hit = false
        let a = ground.natural(place+way*3), b = ground.natural(place-way*3)
        let r = ground.natural(place+right*2.5), l = ground.natural(place-right*2.5)
        grade = (a-b)/6; cross = (l-r)/5
        // Au-delà de 75 % en montée, l'engin n'avance plus sans treuil.
        slipping = lever > 0 && grade > 0.75 || lever < 0 && grade < -0.75
        let goal = slipping ? 0 : Self.limit(grade: grade,lever: lever,tiller: tiller)
        let pull: Float = abs(goal) < abs(speed) || goal*speed < 0 ? 3.2 : 1.7
        speed += max(-pull*dt,min(pull*dt,goal-speed))
        // Les deux chenilles en sens inverse font pivoter sur place.
        let rate = steer*(tiller && speed > 1 ? 0.46 : 0.62)
        turning += (rate-turning)*(1-exp(-6*dt))
        heading += turning*dt*(speed < -0.1 ? -1 : 1)
        if heading > .pi { heading -= 2 * .pi } else if heading < -.pi { heading += 2 * .pi }
        var next = place+way*speed*dt
        // Un fort dévers fait glisser l'engin de côté.
        let drift = max(0,abs(cross)-0.45)*2.4
        if drift > 0 { next += right*copysign(drift,cross)*dt }
        for o in obstacles {
            let away = next-SIMD2(o.x,o.y), d = simd_length(away), room = o.z+2.6
            if d < room, d > 0.01 { next = SIMD2(o.x,o.y)+away/d*room; if abs(speed) > 1 { hit = true }; speed *= 0.3 }
        }
        place = simd_clamp(next,ground.plan.low-400,ground.plan.high+400)
    }
}

/// Partie en cours : engin, neige travaillée, trace et avancement.
struct GroomShift: Sendable {
    struct Mark: Codable, Sendable {
        var x, z, heading, quality: Float
        /// Suite du passage précédent.
        var joined: Bool
    }
    let scene: GroomScene
    var machine: Groomer
    private(set) var field = GroomField()
    private(set) var marks = [Mark]()
    /// Cases damées de chaque piste.
    private(set) var cells = [Int: Set<Int32>]()
    /// Surface passée, en m², recouvrements compris, et distance en mètres.
    private(set) var swept: Double = 0
    private(set) var travelled: Double = 0
    private(set) var elapsed: Double = 0
    private var pending = false
    private var odometer: Float = 0
    /// Carreaux à redessiner.
    private(set) var dirty = Set<SIMD2<Int32>>()
    static let step: Float = 0.5, mark: Float = 1.5
    private static let needed: Float = 0.6
    /// Neige tassée au-delà de la fraise : le bord du velours reste net.
    private static let spill: Float = 0.75

    init(scene: GroomScene, machine: Groomer) { self.scene = scene; self.machine = machine }

    mutating func clean() -> Set<SIMD2<Int32>> { let d = dirty; dirty = []; return d }

    mutating func update(_ dt: Double, ground: GroomGround, obstacles: [SIMD3<Float>] = []) {
        var left = min(0.25,max(0,dt))
        elapsed += left
        while left > 0.0001 {
            let h = Float(min(left,1.0/60)); left -= Double(h)
            let before = machine.place
            machine.update(h,ground: ground,obstacles: obstacles)
            let moved = simd_distance(before,machine.place)
            travelled += Double(moved)
            guard machine.working else { pending = false; odometer = 0; continue }
            odometer += moved
            while odometer >= Self.step {
                odometer -= Self.step
                let p = machine.comb, q = machine.quality
                swept += Double(Self.step*Groomer.width)
                work(p,machine.heading,q,ground.plan)
                if let last = marks.last, pending, simd_distance([last.x,last.z],p) < Self.mark { continue }
                marks.append(Mark(x: p.x,z: p.y,heading: machine.heading,quality: q,joined: pending))
                pending = true
            }
        }
    }

    private mutating func work(_ p: SIMD2<Float>, _ heading: Float, _ quality: Float, _ plan: GroomPlan) {
        let way = SIMD2(sin(heading),-cos(heading)), right = SIMD2(cos(heading),sin(heading))
        // Un second passage finit ce que le premier, trop rapide, a laissé.
        let held = field.value(p), better = 1-(1-held)*(1-quality)
        dirty.formUnion(field.stamp(p,heading: way,half: Groomer.width/2+Self.spill,depth: 1.3,quality: better > 0.96 ? 1 : better))
        guard better >= Self.needed else { return }
        for side in stride(from: -Groomer.width/2+0.4,through: Groomer.width/2-0.4,by: 0.8) {
            guard let near = plan.nearest(p+right*side) else { continue }
            let run = plan.runs[near.run]
            guard near.distance < run.half else { continue }
            let row = min(run.rows-1,Int(near.along/4)), column = max(0,min(run.columns-1,Int((near.side+run.half)/2)))
            cells[near.run,default: []].insert(Int32(row*run.columns+column))
        }
    }

    /// Part damée d'un groupe de tronçons, de 0 à 1.
    func progress(_ runs: [Int], _ plan: GroomPlan) -> Double {
        let total = runs.reduce(0) { $0+plan.runs[$1].cells }
        return total == 0 ? 0 : Double(runs.reduce(0) { $0+(cells[$1]?.count ?? 0) })/Double(total)
    }
    /// Une case vaut 8 m².
    var groomed: Double { Double(cells.values.reduce(0) { $0+$1.count })*8 }

    // Sauvegarde : la trace suffit à retrouver la neige travaillée.
    struct Save: Codable { let scene: GroomScene, marks: [Mark], cells: [Int: Set<Int32>], swept, travelled, elapsed: Double, x, z, heading: Float }
    var save: Save { Save(scene: scene,marks: marks,cells: cells,swept: swept,travelled: travelled,elapsed: elapsed,x: machine.place.x,z: machine.place.y,heading: machine.heading) }
    init(_ save: Save) {
        self.init(scene: save.scene,machine: Groomer(place: [save.x,save.z],heading: save.heading))
        marks = save.marks; cells = save.cells; swept = save.swept; travelled = save.travelled; elapsed = save.elapsed
        for (i,m) in marks.enumerated() {
            let way = SIMD2(sin(m.heading),-cos(m.heading)), here = SIMD2(m.x,m.z)
            var spots = [here]
            if m.joined, i > 0 { let last = SIMD2(marks[i-1].x,marks[i-1].z); spots += [last+(here-last)/3,last+(here-last)*2/3] }
            for p in spots {
                let better = 1-(1-field.value(p))*(1-m.quality)
                _ = field.stamp(p,heading: way,half: Groomer.width/2+Self.spill,depth: 1.3,quality: better > 0.96 ? 1 : better)
            }
        }
    }
}
