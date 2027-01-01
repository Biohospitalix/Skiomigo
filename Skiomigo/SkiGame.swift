import Foundation

/// Le chrono et la vitesse sont ceux de la simulation seule.
struct SkiGameDay: Identifiable {
    let id = UUID()
    let runs: [SkiCourse]
    let latest: Bool

    init(course: SkiCourse) {
        runs = [course]
        latest = false
    }

    init(points: [TrackPoint], segments: [Segment], latest: Bool = false) {
        self.latest = latest
        runs = segments.compactMap { SkiCourse(points: points, run: $0) }
    }
}

/// Épreuves inspirées des disciplines de course, adaptées à la largeur du jeu.
enum SkiEvent: String, CaseIterable {
    case free, slalom, giant, superG = "superg", downhill

    /// Écart de base entre portes, puis réduction dans les murs et les courbes.
    var rhythm: (base: Double, wall: Double, bend: Double) {
        switch self {
        case .free, .giant: (34,12,3)
        case .slalom: (16,4,1.5)
        case .superG: (64,14,5)
        case .downhill: (104,18,8)
        }
    }
    // Demi-largeur de porte et décalage latéral, en fraction de 9 m.
    var half: Double {
        switch self {
        case .slalom: 2.0/9
        case .free, .giant: SkiCourse.Gate.halfWidth
        case .superG: 3.2/9
        case .downhill: 3.7/9
        }
    }
    var amplitude: Double {
        switch self {
        case .free, .giant: 0.445
        case .slalom: 0.27
        case .superG: 0.42
        case .downhill: 0.34
        }
    }
    var topSpeed: Double {
        switch self {
        case .slalom: 15
        case .free, .giant: 27
        case .superG: 32
        case .downhill: 37
        }
    }

    /// Une verte trop plate n'accueille ni slalom ni vitesse. Les épreuves
    /// rapides demandent une rouge ou une noire, longue et vraiment pentue.
    static func allowed(length: Double, drop: Double, difficulty: Difficulty) -> [SkiEvent] {
        let grade = drop/max(1,length), hard = difficulty == .intermediate || difficulty == .advanced || difficulty == .other
        return allCases.filter { event in
            switch event {
            case .free: true
            case .slalom: length >= 120 && grade >= 0.18 && difficulty != .novice
            case .giant: length >= 150 && grade >= 0.10
            case .superG: hard && length >= 900 && drop >= 230 && grade >= 0.19
            case .downhill: hard && length >= 1500 && drop >= 400 && grade >= 0.21
            }
        }
    }
}

struct SkiCourse {
    struct Vertex {
        let east, north, altitude, distance: Double
    }
    struct Gate {
        static let halfWidth = 2.8 / 9.0
        let distance, offset: Double
        var clearance: Double { half-0.028 }
        // Début du tremplin qui précède la porte, dans son alignement.
        var jump: Double? = nil
        var half = Gate.halfWidth
        // Simple repère de tremplin en ski libre, sans piquets ni pénalité.
        var open = false
    }
    /// Tremplin de neige, creusé puis relevé jusqu'à une lèvre nette.
    enum Ramp {
        static let length = 7.0, height = 0.9, halfWidth = 0.2
        static func height(_ s: Double) -> Double { height*(s/length)*(s/length) }
        static func slope(_ s: Double) -> Double { 2*height*s/(length*length) }
    }
    let profiled: Bool
    let event: SkiEvent
    let difficulty: Difficulty
    let shortestInterval: Double
    // Identifiant stable de la géométrie, sans identifiant de sortie ni date.
    let recordKey: String
    var markerCount: Int { Int(ceil(length/100)) }
    let vertices: [Vertex]
    let gates: [Gate]
    let length: Double
    let middle: TrackPoint
    let name: String?
    let track: [TrackPoint]
    var jumps: Int { gates.count { $0.jump != nil } }
    var spacing: Double { length / Double(gates.count + 1) }

    init?(points: [TrackPoint], run: Segment) {
        guard run.kind == .run, run.start >= 0, run.end < points.count, run.end > run.start else { return nil }
        self.init(track: Array(points[run.start...run.end]), name: nil)
    }

    var drop: Double { max(0,vertices[0].altitude-vertices[vertices.count-1].altitude) }
    var events: [SkiEvent] { SkiEvent.allowed(length: length,drop: drop,difficulty: difficulty) }
    /// Épreuve demandée si la piste s'y prête, sinon géant, sinon ski libre.
    func best(_ wanted: SkiEvent) -> SkiEvent {
        let list = events
        return list.contains(wanted) ? wanted : list.contains(.giant) ? .giant : .free
    }
    func staged(_ event: SkiEvent) -> SkiCourse {
        event == self.event ? self : SkiCourse(track: track,name: name,difficulty: difficulty,profiled: profiled,event: event) ?? self
    }
    var topSpeed: Double { min(event.topSpeed,shortestInterval/1.10) }

    init?(track points: [TrackPoint], name: String?, difficulty: Difficulty = .other, profiled: Bool = false, event: SkiEvent = .giant) {
        self.event = event
        self.profiled = profiled
        self.difficulty = difficulty
        guard let start = points.first, points.count > 1 else { return nil }
        self.name = name
        track = points
        var path = [Vertex(east: 0, north: 0, altitude: start.alt, distance: 0)]
        var total = 0.0
        let scale = 111320 * cos(start.lat * .pi / 180)
        for point in points.dropFirst() {
            let x = (point.lon-start.lon) * scale, y = (point.lat-start.lat) * 110540
            let last = path[path.count-1]
            let d = hypot(x-last.east, y-last.north)
            guard d.isFinite, name != nil || d < 220, point.alt.isFinite else { return nil }
            if d < (name == nil ? 3 : 0.1) { continue }
            total += d
            path.append(Vertex(east: x, north: y, altitude: point.alt, distance: total))
        }
        guard total >= (name == nil ? 45 : 0.5), start.alt.isFinite else { return nil }
        middle = points[points.count/2]
        length = total
        vertices = path
        // Géant. Resserrer le rythme dans les murs et les courbes, ouvrir
        // sur les replats. Répartir le reliquat sur tout le tracé.
        func terrain(_ d: Double) -> (grade: Double, bend: Double) {
            let a = Self.interpolate(path, at: max(0,d-22))
            let m = Self.interpolate(path, at: d)
            let b = Self.interpolate(path, at: min(total,d+22))
            let cross = (m.north-a.north)*(b.east-m.east) - (m.east-a.east)*(b.north-m.north)
            let bend = tanh(3*cross/max(1,(m.distance-a.distance)*(b.distance-m.distance)))
            return (min(0.6,max(0,(a.altitude-b.altitude)/max(1,b.distance-a.distance))),bend)
        }
        var distances = [Double]()
        var d = 0.0
        // Un tremplin environ tous les 190 m, sur une pente qui permet de
        // se réceptionner. Son intervalle est allongé pour l'élan et l'envol.
        var ramps = Set<Int>()
        var lastRamp = -110.0
        let rhythm = event.rhythm
        repeat {
            let t = terrain(min(total,d+15)), land = terrain(min(total,d+45))
            let interval = rhythm.base - rhythm.wall*t.grade - rhythm.bend*abs(t.bend)
            if d > 45, d+interval+70 < total, d-lastRamp > 190,
               [t,land].allSatisfy({ (0.1...0.48).contains($0.grade) && abs($0.bend) < 0.4 }) {
                ramps.insert(distances.count)
                lastRamp = d
                d += 32
            }
            d += interval
            distances.append(d)
        } while d < total-rhythm.base*0.41
        if distances.count == 1 { distances = [total/2,total] }
        let scaleDistance = total/distances.last!
        let half = event.half
        var slalom = [Gate]()
        var shortest = total
        let first = terrain(distances[0]*scaleDistance)
        var side = first.bend > 0 ? 1.0 : -1.0
        for (i,distance) in distances.dropLast().enumerated() {
            let position = distance*scaleDistance
            let t = terrain(position)
            // Garder les deux portes successives de part et d’autre de
            // l’axe, en ramenant la ligne vers l’intérieur des lacets.
            let amplitude = (event.amplitude+0.12*t.grade)*(1-0.31*abs(t.bend))
            let offset = max(half-0.95,min(0.95-half,side*amplitude + 0.14*t.bend))
            if event == .free && !ramps.contains(i) { continue }
            let before = event == .free ? max(0,position-60) : slalom.last?.distance ?? 0
            shortest = min(shortest,position-before)
            slalom.append(Gate(distance: position, offset: offset,
                               jump: ramps.contains(i) ? before+(position-before)*0.42 : nil,
                               half: half,open: event == .free))
            side = -side
        }
        gates = slalom
        shortestInterval = event == .free ? 200 : shortest
        var key: UInt64 = 14695981039346656037
        for p in points {
            for value in [p.lat,p.lon,p.alt] {
                key = (key ^ value.bitPattern) &* 1099511628211
            }
        }
        // v2 : vitesse le long de la pente et pénalité par porte manquée.
        // Les temps v1 restent stockés mais ne sont plus comparés.
        recordKey = event.rawValue+".v2." + String(key,radix:16)
    }

    /// Chaque discipline et chaque objectif gardent leur propre record.
    func key(_ style: SkiStyle, jumps: Bool = false) -> String {
        recordKey+(style == .alpine ? "" : "."+style.rawValue)+(jumps ? ".jumps" : "")
    }

    /// Hauteur de neige du tremplin sous un point de la piste.
    func ramp(at d: Double, lane: Double) -> Double {
        for gate in gates {
            guard let start = gate.jump, d >= start, d <= start+Ramp.length,
                  abs(lane-gate.offset) <= Ramp.halfWidth else { continue }
            return Ramp.height(d-start)
        }
        return 0
    }

    func interval(before index: Int) -> Double {
        gates[index].distance - (index == 0 ? 0 : gates[index-1].distance)
    }

    func point(at distance: Double) -> Vertex {
        Self.interpolate(vertices, at: min(length, max(0, distance)))
    }

    private static func interpolate(_ vertices: [Vertex], at d: Double) -> Vertex {
        let index = OutingReplay.index(vertices, at: d, timestamp: { $0.distance }) ?? 0
        let a = vertices[index]
        guard index+1 < vertices.count else { return a }
        let b = vertices[index+1]
        let t = (d-a.distance)/(b.distance-a.distance)
        return Vertex(east: a.east+(b.east-a.east)*t, north: a.north+(b.north-a.north)*t,
                      altitude: a.altitude+(b.altitude-a.altitude)*t, distance: d)
    }
}

/// Mouvement en mètres et secondes le long de la neige, pas à plat sur la carte.
struct SkiRound {
    static let penalty = 3.0
    static let gravity = 9.81
    // Glisse de fartage, puis traînée d'un skieur debout et en recherche de vitesse.
    static let friction = 0.035
    static let upright = 0.0056, tucked = 0.0031

    var avatar = SkiStyle.alpine
    var distance = 0.0
    var target = 0.0
    var lane = 0.0
    var passed = 0
    var score = 0
    var lastHit: Bool?
    var playing = false
    var lateralSpeed = 0.0
    var glide = 6.0
    var brake = 0.0
    var tuck = 0.0
    private(set) var elapsed = 0.0
    private(set) var grade = 0.0
    // Appui sur la neige en fraction du poids. Moins de 1 sur une bosse, plus dans un creux.
    private(set) var load = 1.0
    private(set) var top = 0.0
    // Envol. Hauteur au-dessus de la neige, vitesse verticale et horizontale.
    private(set) var airborne = false
    private(set) var height = 0.0
    private(set) var rise = 0.0
    private var drift = 0.0
    private var ramp: Double?
    private var charge = 0.0
    private(set) var airTime = 0.0
    private(set) var impact = 0.0
    private(set) var landing: Landing?
    private(set) var jumps = 0
    private(set) var flair = 0
    struct Landing: Equatable {
        let time, air, length: Double
        let clean, boosted: Bool
        let points: Int
    }
    /// Chute. Enfourcher, c'est laisser passer un piquet entre ses skis.
    struct Fall: Equatable {
        static let duration = 2.6
        let straddled: Bool
        let side: Double
        var time = 0.0
        var progress: Double { min(1,time/Self.duration) }
    }
    private(set) var fall: Fall?
    private(set) var falls = 0
    private var takeoff = (distance: 0.0,boosted: false)
    static let noticeable = 0.35

    /// Élévation totale des skis : tremplin sous les pieds, ou vol.
    var lift: Double { airborne ? height : ramp.map { SkiCourse.Ramp.height(max(0,distance-$0)) } ?? 0 }
    /// Assiette des skis par rapport à la pente, en radians.
    var attitude: Double {
        if airborne { return max(-0.35,min(0.45,(atan2(rise,max(1,drift))+atan(grade))*0.55)) }
        return ramp.map { atan(SkiCourse.Ramp.slope(max(0,distance-$0))) } ?? 0
    }
    var points: Int { max(0,flair-missed*50) }
    private(set) var splits = [Double]()
    private(set) var trace = [SkiGhost.Sample]()

    var clean: Bool { score == passed }
    var missed: Int { passed-score }
    var total: Double { elapsed + Double(missed)*Self.penalty }

    func speed(on course: SkiCourse) -> Double { min(glide,course.topSpeed) }

    func finalTime(for course: SkiCourse) -> Double? {
        distance >= course.length && passed == course.gates.count && elapsed > 0 ? total : nil
    }

    mutating func advance(_ dt: Double, course: SkiCourse) {
        guard playing, dt > 0 else { return }
        // Un même pas court pour les virages, les franchissements et le chrono.
        var remaining = min(dt,0.25)
        while remaining > 1e-9 && playing {
            let step = min(remaining,1.0/120)
            integrate(step,course: course)
            remaining -= step
        }
    }

    private mutating func integrate(_ step: Double, course: SkiCourse) {
        let previous = (distance,lane,elapsed)
        // Pente lissée sur 20 m, et sa variation pour le délestage.
        let h0 = course.point(at: distance-10), h1 = course.point(at: distance), h2 = course.point(at: distance+10)
        let above = (h0.altitude-h1.altitude)/max(1,h1.distance-h0.distance)
        let below = (h1.altitude-h2.altitude)/max(1,h2.distance-h1.distance)
        grade = (h0.altitude-h2.altitude)/max(1,h2.distance-h0.distance)
        let cosine = 1/hypot(1,grade), sine = grade*cosine
        let hollow = (above-below)/10*cosine*cosine*cosine
        charge += (tuck-charge)*(1-exp(-(tuck > charge ? 9 : 2.6)*step))
        impact = max(0,impact-step*3)
        if var down = fall {
            // Glisser sur le dos, puis se relever presque à l'arrêt.
            down.time += step
            glide = max(1.2,glide-step*7.5)
            lateralSpeed *= exp(-4*step)
            lane = max(-0.93,min(0.93,lane+lateralSpeed*step))
            let slide = glide*cosine
            elapsed += min(step,(course.length-distance)/slide)
            distance = min(course.length,distance+step*slide)
            fall = down.time >= Fall.duration ? nil : down
            if fall == nil { glide = avatar.handling.push }
            record(previous,course: course)
            return
        }
        if airborne {
            load += (0-load)*(1-exp(-12*step))
            fly(step,cosine: cosine,sine: sine,course: course)
            record(previous,course: course)
            return
        }
        let pressure = max(0,min(1.8,cosine+glide*glide*hollow/Self.gravity))
        load += (pressure-load)*(1-exp(-9*step))

        let fast = min(1,max(0,(glide-10)/10)), feel = avatar.handling
        let error = max(-0.88, min(0.88, target))-lane
        // Une bosse allège les skis et un creux les charge. Bas sur les skis,
        // on va plus vite mais on tourne moins court.
        let grip = (4.5-2.1*fast)*feel.grip*max(0.6,min(1.2,load))*(1-0.34*tuck)
        let quick = feel.response
        let acceleration = max(-grip,min(grip,error*(21-7*fast)*quick*quick-lateralSpeed*(7-1.6*fast)*quick))
        let widest = min(1.35,glide*0.82/9)
        lateralSpeed = max(-widest,min(widest,lateralSpeed+step*acceleration))
        lane = max(-0.93,min(0.93,lane+lateralSpeed*step))

        // En traversée, seule une part de la pente fait accélérer.
        let speed = speed(on:course)
        let across = min(0.82,abs(lateralSpeed)*9/max(1,speed))
        let along = sqrt(1-across*across)
        let carving = 0.11*abs(acceleration)*(0.35+0.65*fast)
        let air = (Self.upright+(Self.tucked-Self.upright)*tuck)*feel.drag
        let drag = Self.friction*Self.gravity*load + air*glide*glide + carving + brake*8.5*max(0.5,min(1.2,load))
        let climb = ramp.map { SkiCourse.Ramp.slope(max(0,distance-$0)) } ?? 0
        glide = min(course.topSpeed,max(feel.push,glide+step*(Self.gravity*(sine-climb*cosine)*along-drag)))
        top = max(top,glide)

        // Le tracé est mesuré à plat. Une seconde dans un mur avance donc
        // moins sur la carte qu'une seconde sur un replat.
        let advance = speed*along*cosine
        elapsed += min(step,(course.length-distance)/advance)
        distance = min(course.length,distance+step*advance)
        // Le tremplin se prend par le bas. Le contourner reste possible.
        let next = passed < course.gates.count ? course.gates[passed] : nil
        if ramp == nil, let next, let start = next.jump, previous.0 < start, distance >= start,
           abs(lane-next.offset) <= SkiCourse.Ramp.halfWidth { ramp = start }
        if let start = ramp {
            let along = distance-start
            let wide = abs(lane-(next?.offset ?? lane)) > SkiCourse.Ramp.halfWidth
            if along >= SkiCourse.Ramp.length || wide {
                let s = min(along,SkiCourse.Ramp.length)
                ramp = nil
                leave(advance,climb: wide ? 0 : SkiCourse.Ramp.slope(s),height: SkiCourse.Ramp.height(s))
            }
        } else if cosine+glide*glide*hollow/Self.gravity < 0 {
            // Bosse naturelle : la neige se dérobe plus vite que la chute libre.
            leave(advance,climb: 0,height: 0.01)
        }
        record(previous,course: course)
    }

    private mutating func tumble(straddled: Bool) {
        fall = Fall(straddled: straddled,side: lateralSpeed < 0 ? -1 : 1)
        falls += 1
        ramp = nil
        charge = 0
    }

    private mutating func leave(_ speed: Double, climb: Double, height: Double) {
        airborne = true
        airTime = 0
        self.height = height
        drift = speed
        // Se grouper puis relâcher juste avant la lèvre donne une impulsion.
        let boosted = charge > 0.45 && tuck < 0.25
        rise = speed*(climb-grade)+(boosted ? avatar.handling.pop : 0)
        charge = 0
        takeoff = (distance,boosted)
    }

    private mutating func fly(_ step: Double, cosine: Double, sine: Double, course: SkiCourse) {
        // En l'air, ni carre ni frein. Seulement la gravité et la traînée.
        let air = Self.upright+(Self.tucked-Self.upright)*tuck
        drift = max(3,drift-step*air*drift*drift)
        height += (rise+grade*drift)*step-0.5*Self.gravity*step*step
        rise -= Self.gravity*step
        lane = max(-0.93,min(0.93,lane+lateralSpeed*step))
        airTime += step
        glide = min(course.topSpeed,sqrt(drift*drift+rise*rise+81*lateralSpeed*lateralSpeed))
        elapsed += min(step,(course.length-distance)/drift)
        distance = min(course.length,distance+step*drift)
        guard height <= 0 || distance >= course.length else { return }
        // À la réception, garder la vitesse parallèle à la neige. Le reste
        // est encaissé par les jambes et coûte un peu de vitesse.
        let shock = max(0,-(rise+grade*drift)*cosine)
        let parallel = drift*cosine-rise*sine
        glide = max(5,min(course.topSpeed,hypot(parallel,9*lateralSpeed)*(1-min(0.22,max(0,shock-4)*0.035))))
        airborne = false
        height = 0
        rise = 0
        impact = min(1,shock/7)
        load = min(1.8,1+shock*0.11)
        guard airTime >= Self.noticeable else { return }
        // Trop en travers, la carre accroche. Trop haut, les jambes ne suivent pas.
        if abs(lateralSpeed) > 0.8 || shock > 10.5 { tumble(straddled: false); return }
        let clean = abs(lateralSpeed) < 0.3 && abs(target-lane) < 0.3
        let points = Int((airTime*100).rounded())+(takeoff.boosted ? 25 : 0)+(clean ? 40 : 0)
        jumps += 1
        flair += points
        landing = Landing(time: elapsed,air: airTime,length: distance-takeoff.distance,
                          clean: clean,boosted: takeoff.boosted,points: points)
    }

    private mutating func record(_ previous: (Double,Double,Double), course: SkiCourse) {
        top = max(top,glide)
        if Double(trace.count)*SkiGhost.interval <= elapsed {
            trace.append(.init(distance: Float(distance),lane: Float(lane),lift: Float(lift)))
        }
        if passed < course.gates.count {
            let gate = course.gates[passed]
            if distance >= gate.distance {
                let fraction = (gate.distance-previous.0)/max(0.000001,distance-previous.0)
                let crossing = previous.1 + (lane-previous.1)*fraction
                lastHit = gate.open || abs(crossing-gate.offset) <= gate.clearance
                // Entre le piquet et le bord du fanion, il y a contact. Plus loin,
                // la porte est simplement manquée.
                if lastHit == false, fall == nil, lift < 1.2, abs(crossing-gate.offset) < gate.half+0.125 {
                    tumble(straddled: true)
                }
                if lastHit == true { score += 1 }
                passed += 1
                splits.append(previous.2+(elapsed-previous.2)*fraction+Double(missed)*Self.penalty)
            } else if gate.distance-distance < course.interval(before: passed)*0.45 { lastHit = nil }
        }
        if distance >= course.length { playing = false; lastHit = nil; brake = 0; tuck = 0; fall = nil }
    }

    /// Position visée entre deux portes. Partagée par la ligne bleue et le pilote.
    static func line(_ course: SkiCourse, at distance: Double, lead: Double = 1) -> Double {
        guard let next = course.gates.firstIndex(where: { $0.distance > distance }) else {
            return course.event == .free ? 0 : course.gates.last?.offset ?? 0
        }
        return line(course,at: distance,next: next,lead: lead)
    }

    static func line(_ course: SkiCourse, at distance: Double, next: Int, lead: Double = 1) -> Double {
        let gate = course.gates[next]
        let from = next == 0 ? 0 : course.gates[next-1].offset
        // Avant un tremplin, finir le virage au pied de la rampe puis filer droit.
        let start = next == 0 ? 0 : course.gates[next-1].distance
        let phase = min(1,max(0,(distance-start)/((gate.jump.map { $0-4 } ?? gate.distance)-start)))
        return from+(gate.offset-from)*(0.5-0.5*cos(.pi*min(1,phase*lead)))
    }

    /// Conduite automatique, pour les temps de référence et les prises de vue.
    mutating func pilot(_ course: SkiCourse, limit: Double) {
        brake = min(1,max(0,(glide-limit)*0.6))
        tuck = 0
        guard passed < course.gates.count else { target = lane; brake = 0; tuck = 1; return }
        target = Self.line(course,at: distance,next: passed,lead: 1.55)
        if let start = course.gates[passed].jump, distance > start-14, distance < start+SkiCourse.Ramp.length-1.2 { tuck = 1 }
    }
}

/// Meilleure descente de l'appareil. Jamais transmise.
struct SkiGhost: Codable {
    struct Sample: Codable { let distance, lane, lift: Float }
    static let interval = 0.2
    let time: Double
    let splits: [Double]
    let trace: [Sample]

    func sample(at elapsed: Double) -> (distance: Double, lane: Double, lateral: Double, lift: Double)? {
        let position = elapsed/Self.interval
        guard position >= 0, trace.count > 1, position < Double(trace.count-1) else { return nil }
        let i = Int(position), t = Float(position-Double(i))
        let a = trace[i], b = trace[i+1]
        return (Double(a.distance+(b.distance-a.distance)*t),Double(a.lane+(b.lane-a.lane)*t),
                Double(b.lane-a.lane)/Self.interval,Double(a.lift+(b.lift-a.lift)*t))
    }

    private static func url(_ key: String) -> URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory,in: .userDomainMask,
                                                      appropriateFor: nil,create: true) else { return nil }
        let folder = base.appendingPathComponent("Ghosts",isDirectory: true)
        try? FileManager.default.createDirectory(at: folder,withIntermediateDirectories: true)
        return folder.appendingPathComponent(key+".json")
    }

    static func load(_ key: String) -> SkiGhost? {
        guard let url = url(key), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SkiGhost.self,from: data)
    }

    func save(_ key: String) {
        guard let url = Self.url(key), let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url,options: .atomic)
    }
}

enum SkiMedal: Int, CaseIterable {
    case gold, silver, bronze

    /// Marge sur le meilleur temps de la conduite automatique.
    var margin: Double {
        switch self {
        case .gold: 1.04
        case .silver: 1.14
        case .bronze: 1.32
        }
    }

    static func earned(_ time: Double, reference: Double) -> SkiMedal? {
        guard reference > 0 else { return nil }
        return allCases.first { time <= reference*$0.margin }
    }

    /// Essayer plusieurs allures et garder le meilleur temps, pénalités comprises.
    static func reference(for course: SkiCourse, style: SkiStyle = .alpine) -> (time: Double,points: Int) {
        var best = Double.infinity
        var points = 0
        for limit in stride(from: 8.0,through: 38,by: 2) {
            if Task.isCancelled { return (0,0) }
            var round = SkiRound()
            round.avatar = style
            round.playing = true
            while round.playing {
                round.pilot(course,limit: limit)
                round.advance(1.0/30,course: course)
            }
            best = min(best,round.finalTime(for: course) ?? .infinity)
            points = max(points,round.points)
        }
        return (best.isFinite ? best : 0,points)
    }

    /// Part des points de la conduite automatique, arrondie à la dizaine.
    func threshold(_ reference: Int) -> Int {
        let share = switch self { case .gold: 0.95; case .silver: 0.72; case .bronze: 0.45 }
        return Int(Double(reference)*share/10)*10
    }

    static func earned(points: Int, reference: Int) -> SkiMedal? {
        guard reference > 0, points > 0 else { return nil }
        return allCases.first { points >= $0.threshold(reference) }
    }
}

/// Inclinaison de l'appareil. Vers l'avant on se groupe, vers soi on freine.
enum SkiTilt {
    static let dead = 5.0
    // Presque à plat, l'avant et l'arrière se confondent : garder le doigt.
    static let flattest = 68.0

    /// Angle en degrés, 0 appareil vertical et 90 posé sur le dos, dans toutes les orientations.
    static func angle(_ x: Double, _ y: Double, _ z: Double) -> Double { atan2(-z,hypot(x,y))*180 / .pi }

    static func controls(_ angle: Double, neutral: Double) -> (tuck: Double, brake: Double) {
        let lean = angle-neutral
        return (min(1,max(0,(lean-dead)/12)),min(1,max(0,(-lean-dead)/14)))
    }
}
