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
        case .free, .giant: (47,26,3)
        case .slalom: (25,8,1.5)
        case .superG: (78,30,5)
        case .downhill: (120,34,8)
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
        case .free, .giant: 0.42
        case .slalom: 0.255
        case .superG: 0.42
        case .downhill: 0.34
        }
    }
    var topSpeed: Double {
        switch self {
        case .slalom: 16
        case .free, .giant: 30
        case .superG: 35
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

/// État de la neige sur toute la descente.
enum SkiSnow: String, CaseIterable { case groomed, powder, moguls }

/// Champ de bosses, en mètres le long de la piste et en travers. Creusées par les
/// virages, elles sont en quinconce : d'une rangée à l'autre, le creux change de côté.
/// Leur taille suit la pente. Leur place exacte est inventée, aucune donnée ne la donne.
struct SkiMoguls {
    static let pitch = 10.0, breadth = 6.0, step = 5.0
    private let size: [Double]

    init(length: Double, grade: (Double) -> Double) {
        let n = Int(length/Self.step)+2
        let raw = (0..<n).map { i -> Double in
            let d = Double(i)*Self.step
            // Ni au portillon ni sur la ligne d'arrivée, ni sur un replat.
            return (0.26+0.7*Self.smooth(0.18,0.5,grade(d)))*Self.smooth(0.08,0.2,grade(d))*Self.smooth(18,55,d)*Self.smooth(12,45,length-d)
        }
        size = raw.indices.map { i in
            let near = raw[max(0,i-3)...min(n-1,i+3)]
            return near.reduce(0,+)/Double(near.count)
        }
    }

    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = max(0,min(1,(x-a)/(b-a)))
        return t*t*(3-2*t)
    }

    /// Hauteur d'une bosse entre le creux et la crête, à cette distance.
    func size(at d: Double) -> Double {
        let t = max(0,min(Double(size.count-1),d/Self.step)), i = min(size.count-2,Int(t))
        return size[i]+(size[i+1]-size[i])*(t-Double(i))
    }

    /// Hauteur de neige en mètres, et position de 0 (creux) à 1 (crête).
    func height(_ d: Double, lane: Double) -> (rise: Double, crest: Double) {
        let big = size(at: d), x = lane*9
        guard big > 0.001, abs(x) < 10 else { return (0,0) }
        // Déformées pour n'avoir ni ligne droite ni bosses jumelles.
        let u = d/Self.pitch+0.13*sin(d*0.071+x*0.23)+0.07*sin(x*0.51-d*0.043)
        let v = x/Self.breadth+0.12*sin(d*0.113+1.7)+0.08*sin(d*0.047-x*0.19)
        let c = 0.5+0.5*cos(2 * .pi*u)*cos(2 * .pi*v)
        let crest = c*c*(1.6-0.6*c)
        let uneven = 0.82+0.18*sin(d*0.19+x*0.37+2*sin(d*0.031))
        return (big*uneven*crest*(1-Self.smooth(7.4,10,abs(x))),crest)
    }
}

struct SkiCourse {
    struct Vertex {
        let east, north, altitude, distance: Double
    }
    /// En dessous, la pente ne relance plus le skieur : pas de virage imposé.
    static let level = 0.12
    struct Gate {
        static let halfWidth = 2.8 / 9.0
        let distance, offset: Double
        var clearance: Double { half-0.028 }
        /// Largeur du fanion, en mètres. Aucun en slalom : piquets seuls.
        static let panel = 0.82
        /// Du piquet intérieur au bord du fanion, plus la demi-largeur du skieur.
        /// Ce qui est dessiné est ce qui fait tomber.
        var reach: Double { half+(flagged ? Self.panel/9 : 0)+0.025 }
        // Début du tremplin qui précède la porte, dans son alignement.
        var jump: Double? = nil
        var half = Gate.halfWidth
        // Simple repère de tremplin en ski libre, sans piquets ni pénalité.
        var flagged = true
        var open = false
    }
    /// Tremplin de neige, creusé puis relevé jusqu'à une lèvre nette.
    enum Ramp {
        static let length = 7.0, height = 0.9, halfWidth = 0.2
        static func height(_ s: Double) -> Double { height*(s/length)*(s/length) }
        static func slope(_ s: Double) -> Double { 2*height*s/(length*length) }
    }
    /// Bosse naturelle : la pente casse net. Lue dans le relief, seulement là où
    /// le profil est assez fin pour la voir. Elle occupe toute la largeur.
    struct Bump {
        /// Zone avant la cassure où le geste de frein sert d'appel.
        static let call = 14.0
        /// Chute relative la plus forte à l'envol, en m/s, comme sur un tremplin.
        static let strongest = 7.0
        let distance, before, after: Double
    }
    let bumps: [Bump]
    let profiled: Bool
    /// Piste jamais damée, ni portes ni filets.
    let wild: Bool
    let snow: SkiSnow
    var powder: Bool { snow == .powder }
    let moguls: SkiMoguls?
    /// Neiges proposées. Les bosses demandent une rouge, une noire, ou une trace
    /// GPS aussi raide.
    var snows: [SkiSnow] { Self.snows(wild: wild,difficulty: difficulty,grade: drop/max(1,length)) }
    private static func snows(wild: Bool, difficulty: Difficulty, grade: Double) -> [SkiSnow] {
        let steep = difficulty == .intermediate || difficulty == .advanced || difficulty == .other && grade >= 0.25
        return (wild ? [] : [.groomed])+[.powder]+(steep ? [.moguls] : [])
    }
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
    /// Tremplins et bosses naturelles.
    var jumps: Int { gates.count { $0.jump != nil }+bumps.count }
    var spacing: Double { length / Double(gates.count + 1) }

    init?(points: [TrackPoint], run: Segment) {
        guard run.kind == .run, run.start >= 0, run.end < points.count, run.end > run.start else { return nil }
        self.init(track: Array(points[run.start...run.end]), name: nil)
    }

    var drop: Double { max(0,vertices[0].altitude-vertices[vertices.count-1].altitude) }
    var events: [SkiEvent] { wild || snow != .groomed ? [.free] : SkiEvent.allowed(length: length,drop: drop,difficulty: difficulty) }
    /// Épreuve demandée si la piste s'y prête, sinon géant, sinon ski libre.
    func best(_ wanted: SkiEvent) -> SkiEvent {
        let list = events
        return list.contains(wanted) ? wanted : list.contains(.giant) ? .giant : .free
    }
    func staged(_ event: SkiEvent, snow: SkiSnow? = nil) -> SkiCourse {
        let snow = snow.map { snows.contains($0) ? $0 : snows[0] } ?? self.snow
        return event == self.event && snow == self.snow ? self :
            SkiCourse(track: track,name: name,difficulty: difficulty,profiled: profiled,event: event,powder: wild,snow: snow) ?? self
    }
    var topSpeed: Double { min(event.topSpeed,shortestInterval/1.10) }

    init?(track points: [TrackPoint], name: String?, difficulty: Difficulty = .other, profiled: Bool = false, event wanted: SkiEvent = .giant, powder: Bool = false, snow chosen: SkiSnow? = nil, kickers: Bool = true) {
        let snow = chosen ?? (powder ? .powder : .groomed)
        let event = powder || snow != .groomed ? .free : wanted
        self.event = event
        wild = powder
        self.snow = snow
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
        moguls = snow != .moguls ? nil : SkiMoguls(length: total) { d in
            let a = Self.interpolate(path,at: max(0,d-12)), b = Self.interpolate(path,at: min(total,d+12))
            return (a.altitude-b.altitude)/max(1,b.distance-a.distance)
        }
        // Le relief place les portes : serrées dans les murs, calées sur les
        // ruptures de pente, absentes des replats où il faut garder l'élan.
        func terrain(_ d: Double) -> (grade: Double, bend: Double) {
            let a = Self.interpolate(path, at: max(0,d-22))
            let m = Self.interpolate(path, at: d)
            let b = Self.interpolate(path, at: min(total,d+22))
            let cross = (m.north-a.north)*(b.east-m.east) - (m.east-a.east)*(b.north-m.north)
            let bend = tanh(3*cross/max(1,(m.distance-a.distance)*(b.distance-m.distance)))
            return (min(0.6,max(0,(a.altitude-b.altitude)/max(1,b.distance-a.distance))),bend)
        }
        func rupture(_ d: Double) -> Double {
            let a = Self.interpolate(path,at: max(0,d-25)), m = Self.interpolate(path,at: d), b = Self.interpolate(path,at: min(total,d+25))
            return abs((a.altitude-m.altitude)/max(1,m.distance-a.distance)-(m.altitude-b.altitude)/max(1,b.distance-m.distance))
        }
        func fall(_ a: Double,_ b: Double) -> Double {
            (Self.interpolate(path,at: a).altitude-Self.interpolate(path,at: b).altitude)/(b-a)
        }
        var found = [Bump]()
        for x in stride(from: 60,to: max(60,total-90),by: 2.5) where path.count(where: { abs($0.distance-x-5) < 25 }) >= 8 {
            let bump = Bump(distance: x,before: fall(x-18,x),after: fall(x+2,x+30))
            let gap = bump.after-bump.before
            guard gap >= 0.13, bump.after >= 0.17, bump.before > -0.05, fall(x+20,x+50) > bump.before+0.08 else { continue }
            // Une cassure par bosse, la plus nette.
            if let last = found.last, x-last.distance < 150 {
                if gap > last.after-last.before { found[found.count-1] = bump }
            } else { found.append(bump) }
        }
        bumps = found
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
            if d > 45, d+interval+70 < total, d-lastRamp > 190, !found.contains(where: { $0.distance > d-60 && $0.distance < d+interval+110 }),
               [t,land].allSatisfy({ (0.1...0.48).contains($0.grade) && abs($0.bend) < 0.4 }) {
                ramps.insert(distances.count)
                lastRamp = d
                d += 32
                d += interval
            } else {
                d += interval
                if event != .free {
                    // Sur un replat, filer droit. Une porte de loin en loin garde la ligne.
                    let limit = d+max(130,rhythm.base*1.5)
                    while d < min(limit,total), terrain(d).grade < Self.level { d += 5 }
                    // Retarder un peu la porte pour tourner sur la rupture.
                    let here = stride(from: d,through: min(total,d+interval*0.4),by: 3)
                    if let edge = here.max(by: { rupture($0) < rupture($1) }), rupture(edge) > 0.05 { d = edge }
                }
            }
            // Aucune porte pendant le vol ni la réception.
            if event != .free, let bump = found.first(where: { d > $0.distance-4 && d < $0.distance+48 }) { d = bump.distance+48 }
            distances.append(d)
        } while d < total-rhythm.base*0.41
        // La dernière marque est l'arrivée, à bonne distance de la dernière porte.
        distances.removeAll { $0 > total-rhythm.base*0.55 }
        if distances.isEmpty { distances = [total/2] }
        let half = event.half
        var slalom = [Gate]()
        var shortest = total
        let first = terrain(distances[0])
        var side = first.bend > 0 ? 1.0 : -1.0
        for (i,position) in distances.enumerated() {
            let t = terrain(position)
            // Garder les deux portes successives de part et d’autre de
            // l’axe, en ramenant la ligne vers l’intérieur des lacets.
            // Sur une pente douce, les portes se rapprochent de l'axe.
            let drive = event == .free ? 1 : min(1,max(0.2,(t.grade-0.04)/0.10))
            let amplitude = (event.amplitude+0.12*t.grade)*(1-0.31*abs(t.bend))*drive
            let offset = max(half-0.95,min(0.95-half,side*amplitude + 0.14*t.bend*drive))
            // Pas de tremplin taillé dans un champ de bosses.
            if event == .free && (!ramps.contains(i) || snow == .moguls || !kickers) { continue }
            let before = event == .free ? max(0,position-60) : slalom.last?.distance ?? 0
            shortest = min(shortest,position-before)
            slalom.append(Gate(distance: position, offset: offset,
                               jump: ramps.contains(i) ? before+(position-before)*0.42 : nil,
                               half: half,flagged: event != .slalom,open: event == .free))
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
        // La même piste damée ou non ne donne pas des temps comparables.
        if snow == .powder { key = (key ^ 0x706f7564) &* 1099511628211 }
        if snow == .moguls { key = (key ^ 0x6d6f6775) &* 1099511628211 }
        // v4 : virages qui gardent l'élan, portes plus espacées et figures.
        // v5 : les skis ne suivent plus les courbes de la piste tout seuls.
        // Les temps des versions précédentes restent stockés mais ne sont plus comparés.
        recordKey = event.rawValue+".v5." + String(key,radix:16)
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

    /// Bosse à prendre : dans la zone d'appel, juste avant la cassure.
    func calling(at d: Double) -> Bool { bumps.contains { d > $0.distance-Bump.call && d <= $0.distance } }

    func interval(before index: Int) -> Double {
        gates[index].distance - (index == 0 ? 0 : gates[index-1].distance)
    }

    /// Courbure du tracé vu de dessus, en radians par mètre, positive à droite.
    /// Les directions sont prises sur 24 m pour ignorer les angles du relevé.
    func bend(at distance: Double) -> Double {
        let a = point(at: distance-24), b = point(at: distance), c = point(at: distance+24)
        let u = (b.east-a.east,b.north-a.north), v = (c.east-b.east,c.north-b.north)
        guard hypot(u.0,u.1) > 1, hypot(v.0,v.1) > 1 else { return 0 }
        return max(-0.05,min(0.05,atan2(u.1*v.0-u.0*v.1,u.0*v.0+u.1*v.1)/24))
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
    static let friction = 0.040, deepFriction = 0.085
    static let upright = 0.0044, tucked = 0.0024
    // Plus grand angle de traversée et adhérence latérale sur neige damée.
    static let widest = 0.60, hold = 27.0
    /// Angle atteint commande à fond. Il se resserre avec la vitesse, sinon un
    /// même appui ferait traverser toute la piste dès 70 km/h.
    static func widest(at glide: Double) -> Double { widest-0.28*min(1,max(0,(glide-9)/17)) }

    var avatar = SkiStyle.alpine
    var distance = 0.0
    var event = SkiEvent.giant
    // Entraînement : allure limitée et piquets sans chute. Mode Arcade : les
    // changements de ligne sont exécutés pour le joueur. Ni l'un ni l'autre
    // n'entre au Top 10, et chacun garde son propre record.
    var training = false
    var arcade = false
    static let trainingSpeed = 13.0
    /// Tutoriel terminé : la limite de vitesse saute, la descente reste hors Top 10.
    var released = false
    var capped: Bool { training && !released }
    var ranked: Bool { !training && !arcade }
    // Consigne du joueur, de -1 à 1. Elle fixe l'angle des skis, jamais une
    // position : lâcher tout remet les skis dans la pente.
    var steer = 0.0
    // Cap des skis par rapport à l'axe de la piste, en radians.
    private(set) var heading = 0.0
    /// Direction que gardent les skis sans appui, par rapport à l'axe de la
    /// piste. Quand la piste tourne, ils suivent la pente avec un petit retard :
    /// environ une demi-seconde à 50 km/h sur une rouge, moins si c'est raide,
    /// plus sur un replat. Une courbe serrée demande donc encore un appui.
    private(set) var bearing = 0.0
    /// Le skieur laisse ses skis chercher la pente, bien plus vite qu'un objet
    /// qui glisse (1). À 1, chaque courbe le jetait dehors. Sans retard, c'est un rail.
    private static let fallLine = 11.0
    /// Accélération due à la courbe du tracé, en largeurs de piste par seconde².
    private var swing = 0.0
    /// Ce que la posture retire au mouvement mesuré depuis l'axe : un skieur qui
    /// file droit ne se penche pas parce que la piste tourne.
    var sway: Double { 0.68*swing-0.33*glide*sin(bearing)/9 }
    /// Consigne qui tient un angle de skis. L'inverse de celle du moteur.
    func command(_ angle: Double) -> Double {
        let most = Self.widest(at: glide), room = angle > bearing ? most-bearing : most+bearing
        return max(-1,min(1,(angle-bearing)/max(0.05,room)))
    }
    var lane = 0.0
    var passed = 0
    var score = 0
    var lastHit: Bool?
    var playing = false
    var lateralSpeed = 0.0
    /// Part de dérapage, de 0 (virage carvé, la vitesse reste) à 1 (skis en
    /// travers, virage court, neige soulevée et vitesse perdue).
    private(set) var skid = 0.0
    // Élan du portillon de départ.
    /// Élan au portillon : quelques poussées de bâtons, environ 20 km/h.
    static let launch = 5.5
    /// Poussée de bâtons et pas de patineur, qui s'éteint quand on va plus vite.
    static let skating = 1.8
    var glide = SkiRound.launch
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
    /// Appel donné devant une bosse naturelle.
    private var called = false
    private(set) var airTime = 0.0
    private(set) var impact = 0.0
    private(set) var landing: Landing?
    private(set) var jumps = 0
    private(set) var flair = 0
    struct Landing: Equatable {
        let time, air, length: Double
        let clean, boosted: Bool
        let points: Int
        var spins = 0, flips = 0
    }
    /// Chute. Enfourcher, c'est laisser passer un piquet entre ses skis.
    struct Fall: Equatable {
        let straddled: Bool
        let side: Double
        /// Plus on tombe vite, plus on glisse longtemps avant de se relever.
        let duration: Double
        var time = 0.0
        var progress: Double { min(1,time/duration) }
    }
    private(set) var fall: Fall?
    private(set) var falls = 0
    /// Instant du dernier piquet touché quand l'allure est bridée : pas de chute.
    private(set) var bumped: Double?
    private var takeoff = (distance: 0.0,boosted: false)

    /// Figures en l'air. Un appui à gauche ou à droite lance un tour complet,
    /// le frein lance un salto. Chaque nouvel appui en ajoute un. Rien ne part
    /// tout seul, et une figure lancée trop tard finit dans la neige.
    enum Trick { static let spin = 0.55, flip = 0.70, slack = Double.pi/3 }
    private(set) var spin = 0.0, flip = 0.0
    private var spinGoal = 0.0, flipGoal = 0.0
    private var spinReady = false, flipReady = false
    var tricking: Bool { spin != spinGoal || flip != flipGoal }
    static let noticeable = 0.35

    /// Élévation totale des skis : tremplin sous les pieds, ou vol.
    var lift: Double { airborne ? height : (ramp.map { SkiCourse.Ramp.height(max(0,distance-$0)) } ?? 0)+swell.rise }
    /// Élévation que suit la caméra. Le buste reste calme, les jambes avalent les bosses.
    var hover: Double { lift-0.8*(airborne ? 0 : swell.rise) }
    /// Bosse sous les skis : hauteur, pente et courbure dans le sens de la marche.
    private(set) var swell = (rise: 0.0,slope: 0.0,curve: 0.0,crest: 0.0)
    /// Ce que les jambes n'absorbent pas.
    private static let stiff = 0.27
    /// Vitesse verticale encaissée à la réception. Dans les bosses, on retombe
    /// souvent sur la face montante : il faut y aller moins vite.
    private static let toughest = 10.5, bumpiest = 6.5
    /// Assiette des skis par rapport à la pente, en radians.
    var attitude: Double {
        if airborne { return max(-0.35,min(0.45,(atan2(rise,max(1,drift))+atan(grade))*0.55)) }
        return ramp.map { atan(SkiCourse.Ramp.slope(max(0,distance-$0))) } ?? atan(swell.slope)
    }
    var points: Int { max(0,flair-missed*50) }
    private(set) var splits = [Double]()
    private(set) var trace = [SkiGhost.Sample]()

    var clean: Bool { score == passed }
    var missed: Int { passed-score }
    var total: Double { elapsed + Double(missed)*Self.penalty }

    func limit(on course: SkiCourse) -> Double { capped ? min(Self.trainingSpeed,course.topSpeed) : course.topSpeed }
    func speed(on course: SkiCourse) -> Double { min(glide,limit(on: course)) }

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
        swell = bump(course)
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
            fall = down.time >= down.duration ? nil : down
            heading = 0; bearing = 0; swing = 0
            if fall == nil { glide = 3 }
            record(previous,course: course)
            return
        }
        if airborne {
            load += (0-load)*(1-exp(-12*step))
            fly(step,cosine: cosine,sine: sine,course: course)
            record(previous,course: course)
            return
        }
        let pressure = max(0,min(1.8,cosine+glide*glide*(hollow+Self.stiff*swell.curve*cosine*cosine)/Self.gravity))
        load += (pressure-load)*(1-exp(-9*step))

        let feel = avatar.handling
        // Sur un tremplin ou une bosse, le geste de frein est l'appel du saut.
        // Il ne ralentit pas.
        let calling = ramp != nil || course.calling(at: distance)
        if calling { if self.brake > 0.5, charge > 0.45 { called = true } } else { called = false }
        let brake = calling ? 0 : self.brake
        let bend = course.bend(at: distance), curve = bend*glide*cos(heading)*cosine*step
        swing = bend*glide*glide/9
        bearing = max(-Self.widest,min(Self.widest,(bearing-curve)*exp(-step*Self.fallLine*Self.gravity*max(0,sine)/max(3,glide))))
        heading = max(-1.2,min(1.2,heading-curve))
        let before = heading
        // Une bosse allège les skis et un creux les charge. Bas sur les skis,
        // on va plus vite mais on tourne moins court.
        let grip = Self.hold*feel.grip*max(0.6,min(1.2,load))*(1-0.1*tuck)
        // Le ski rejoint l'angle demandé sans jamais le dépasser. À grande
        // vitesse, la même adhérence le fait pivoter moins vite.
        // Freiner en tournant met les skis en travers. Renverser la commande d'un
        // coup fait aussi décrocher un peu les carres.
        let whip = min(0.6,max(0,abs(aimed(Self.widest(at: glide))-heading)-0.45)*2)
        let pivot = min(1,brake)*min(1,max(0,(abs(steer)-0.15)/0.35))
        skid += (max(whip,pivot)-skid)*(1-exp(-9*step))
        let most = Self.widest(at: glide)+0.24*pivot*skid
        let aim = aimed(most)
        // Relâcher ramène les skis en douceur. Les demander de l'autre côté les ramène
        // plus vite, peu à peu : au repos, le signe d'un arrondi ne doit rien décider.
        let across = aim*heading < 0 ? abs(aim) : 0
        let delay = across > 0 || abs(aim) < abs(heading) ? 0.22-0.1*min(1,across/0.15) : 0.12
        // Dans la neige profonde, le ski pivote moins vite et la neige freine.
        // Sur une crête, les spatules et les talons sont en l'air : c'est là qu'on tourne.
        let agility = feel.response*(course.powder ? 0.78 : 1)*(1+0.45*swell.crest)*(1+0.5*skid)
        let quickest = min(3.1*agility,grip*(1+0.6*skid)/max(4,glide))
        let rate = max(-quickest,min(quickest,(aim-heading)*agility/delay))
        heading += step*rate
        // Le bord de la piste repousse vers l'intérieur, sans rebond.
        let room = max(0,0.93-abs(lane))/0.16
        // La neige non damée du bord freine celui qui s'y laisse porter, pas
        // celui qui la longe tout droit.
        let outward = max(abs(heading),aim*lane > 0 ? abs(aim) : 0)
        let soft = heading*lane > 0 ? max(0,1-room)*min(1,outward/0.01) : 0
        if room < 1, heading*lane > 0 { heading = copysign(min(abs(heading),(Self.widest+0.24*skid)*room),heading) }
        lateralSpeed = glide*sin(heading)/9
        lane = max(-0.93,min(0.93,lane+lateralSpeed*step))

        // Une courbe propre garde l'élan : la traversée ne coûte qu'un peu de pente.
        let speed = speed(on:course)
        let along = cos(heading), push = 0.5+0.5*along
        let carving = 0.008*abs(heading-before)/step*glide
        let air = (Self.upright+(Self.tucked-Self.upright)*tuck)*feel.drag
        let drag = (course.powder ? Self.deepFriction : Self.friction)*Self.gravity*load + air*glide*glide + carving + soft*3 + (brake*(8.5-2.5*pivot)+2.5*skid*(1-brake))*max(0.5,min(1.2,load))
            // Chaque bosse prise de face rend un peu d'élan aux jambes. Le creux en coûte moins.
            + Self.jolt*max(0,-swell.curve)*glide*glide
        let climb = (ramp.map { SkiCourse.Ramp.slope(max(0,distance-$0)) } ?? 0)+swell.slope
        // À basse vitesse le skieur pousse. Aucune vitesse n'est garantie :
        // sur un plat, l'élan s'use pour de vrai.
        let stride = (1-min(1,self.brake))*Self.skating*max(0,1-glide/feel.push)
        glide = min(limit(on: course),max(1.5,glide+step*(Self.gravity*(sine-climb*cosine)*push-drag+stride)))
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
        } else if let bump = course.bumps.first(where: { previous.0 < $0.distance && distance >= $0.distance }) {
            // Décoller dans l'axe de la pente d'avant. Prise de travers, la bosse
            // s'avale avec les jambes.
            if abs(lateralSpeed) < 0.5 {
                let drop = min(bump.after-bump.before,SkiCourse.Bump.strongest/advance)
                leave(advance,climb: grade-(bump.after-drop),height: 0.01)
            }
        } else if course.moguls != nil, cosine+glide*glide*(hollow+Self.stiff*swell.curve*cosine*cosine)/Self.gravity < 0 {
            // Trop vite pour les jambes : la bosse renvoie en l'air.
            swell = bump(course)
            leave(advance,climb: swell.slope,height: swell.rise+0.01)
        } else if abs(lateralSpeed) < 0.5, cosine+glide*glide*hollow/Self.gravity < 0, !course.bumps.contains(where: { abs($0.distance-distance) < 20 }) {
            // Bosse naturelle : la neige se dérobe plus vite que la chute libre.
            leave(advance,climb: 0,height: 0.01)
        }
        record(previous,course: course)
    }

    private static let jolt = 0.43

    private func bump(_ course: SkiCourse) -> (rise: Double,slope: Double,curve: Double,crest: Double) {
        guard let moguls = course.moguls else { return (0,0,0,0) }
        // Un ski porte sur environ 1,6 m de neige.
        let reach = 0.8, dx = reach*cos(heading), dy = reach*sin(heading)/9
        let here = moguls.height(distance,lane: lane)
        let back = moguls.height(distance-dx,lane: lane-dy).rise, ahead = moguls.height(distance+dx,lane: lane+dy).rise
        return (here.rise,(ahead-back)/(2*reach),(ahead+back-2*here.rise)/(reach*reach),here.crest)
    }

    private mutating func tumble(straddled: Bool) {
        skid = 0
        fall = Fall(straddled: straddled,side: lateralSpeed < 0 ? -1 : 1,duration: max(2.6,min(4.2,(glide-2)/7.5)))
        falls += 1
        ramp = nil
        charge = 0
    }

    /// Consigne qui amène sur une ligne et s'y pose. Sert aux changements de
    /// ligne demandés en mode Arcade, aux temps de référence et aux prises de vue.
    func steer(toward line: Double) -> Double {
        let error = (line-lane)*9
        let sine = max(-0.56,min(0.56,error*2.7/max(6,glide)))
        return command(asin(sine))
    }

    /// Angle demandé. Sans appui, les skis gardent leur direction. Un appui
    /// franc donne toujours l'angle complet, même contre la courbe.
    private func aimed(_ most: Double) -> Double {
        let hand = max(-1,min(1,steer))
        return max(-most,min(most,bearing+hand*(most-bearing*(hand < 0 ? -1 : 1))))
    }

    private mutating func leave(_ speed: Double, climb: Double, height: Double) {
        airborne = true
        airTime = 0
        skid = 0
        spin = 0; flip = 0; spinGoal = 0; flipGoal = 0
        // La commande tenue au décollage reste celle du virage.
        spinReady = abs(steer) < 0.12; flipReady = brake < 0.1
        self.height = height
        drift = speed
        // Se grouper puis relâcher juste avant la lèvre donne une impulsion.
        // Il faut s'être vraiment redressé : rester à demi groupé ne suffit pas.
        let boosted = called || charge > max(0.45,tuck+0.15) && tuck < 0.72
        called = false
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
        // En l'air aussi, on va tout droit quand la piste tourne.
        let bend = course.bend(at: distance)
        swing = bend*drift*drift/9
        lateralSpeed -= swing*step
        bearing = max(-Self.widest,min(Self.widest,bearing-bend*drift*step))
        lane = max(-0.93,min(0.93,lane+lateralSpeed*step))
        airTime += step
        trick(step,cosine: cosine)
        glide = min(limit(on: course),sqrt(drift*drift+rise*rise+81*lateralSpeed*lateralSpeed))
        elapsed += min(step,(course.length-distance)/drift)
        distance = min(course.length,distance+step*drift)
        swell = bump(course)
        guard height <= swell.rise || distance >= course.length else { return }
        // À la réception, garder la vitesse parallèle à la neige. Le reste
        // est encaissé par les jambes et coûte un peu de vitesse.
        let shock = max(0,(swell.slope*drift-rise-grade*drift)*cosine)
        let parallel = drift*cosine-rise*sine
        glide = max(5,min(limit(on: course),hypot(parallel,9*lateralSpeed)*(1-min(0.22,max(0,shock-4)*0.035))))
        airborne = false
        heading = max(-Self.widest,min(Self.widest,asin(max(-0.9,min(0.9,9*lateralSpeed/max(5,glide))))))
        height = 0
        rise = 0
        impact = min(1,shock/7)
        load = min(1.8,1+shock*0.11)
        // Une rotation presque finie se rattrape, une moitié de tour non.
        let missing = max(abs(spinGoal-spin),flipGoal-flip)
        let turns = Int((abs(spinGoal)/(2 * .pi)).rounded()), loops = Int((flipGoal/(2 * .pi)).rounded())
        spin = 0; flip = 0; spinGoal = 0; flipGoal = 0
        if missing > Trick.slack { tumble(straddled: false); return }
        guard airTime >= Self.noticeable else { return }
        // Trop en travers, la carre accroche. Trop haut, les jambes ne suivent pas.
        if abs(lateralSpeed) > 0.8 || shock > (course.moguls == nil ? Self.toughest : Self.bumpiest) { tumble(straddled: false); return }
        let clean = abs(lateralSpeed) < 0.3 && abs(steer) < 0.5
        let points = Int((airTime*100).rounded())+(takeoff.boosted ? 25 : 0)+(clean ? 40 : 0)
            + 200*turns*(turns+1)/2 + 300*loops*(loops+1)/2
        jumps += 1
        flair += points
        landing = Landing(time: elapsed,air: airTime,length: distance-takeoff.distance,
                          clean: clean,boosted: takeoff.boosted,points: points,spins: turns,flips: loops)
    }

    private mutating func trick(_ step: Double, cosine: Double) {
        let turn = 2 * Double.pi
        // Trop tard pour finir, l'appui prépare déjà le virage suivant.
        // Temps de vol restant au-dessus d'une pente constante.
        let sink = rise+grade*drift
        let left = (sink+sqrt(max(0,sink*sink+2*Self.gravity*max(0,height))))/Self.gravity
        if abs(steer) < 0.12 { spinReady = true }
        else if spinReady, abs(steer) > (arcade ? 0.8 : 0.28), left > Trick.spin*0.75,
                spinGoal == 0 || steer*spinGoal > 0 {
            spinGoal += copysign(turn,steer)
            spinReady = false
        }
        if brake < 0.1 { flipReady = true }
        else if flipReady, brake > 0.5, left > Trick.flip*0.72 { flipGoal += turn; flipReady = false }
        spin += max(-step*turn/Trick.spin,min(step*turn/Trick.spin,spinGoal-spin))
        flip += min(step*turn/Trick.flip,flipGoal-flip)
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
                // Du piquet au bord du fanion, il y a contact. Plus loin, la porte
                // est simplement manquée. Le haut du fanion est à 1,6 m.
                if lastHit == false, fall == nil, lift < 1.6, abs(crossing-gate.offset) < gate.reach {
                    if capped { bumped = elapsed; glide = max(5,glide*0.55) } else { tumble(straddled: true) }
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

    /// Montrer un instant enregistré au GPS. Rien n'est simulé : ni pente, ni frein,
    /// ni saut. `turning` est l'accélération latérale, en largeurs par seconde².
    mutating func show(_ course: SkiCourse, distance: Double, lane: Double, lateral: Double, turning: Double, speed: Double, at time: Double, playing: Bool) {
        self.distance = min(course.length,max(0,distance))
        self.lane = max(-0.93,min(0.93,lane))
        lateralSpeed = lateral
        heading = atan2(9*lateral,max(6,speed))
        steer = max(-1,min(1,turning*0.8))
        glide = speed
        elapsed = time
        // Un skieur rapide et droit se baisse un peu.
        tuck = 0.7*max(0,min(1,(speed-14)/8))*(1-abs(steer))
        let a = course.point(at: distance-10), b = course.point(at: distance+10)
        grade = (a.altitude-b.altitude)/max(1,b.distance-a.distance)
        load = 1/hypot(1,grade)
        self.playing = playing
    }

    /// Conduite automatique, pour les temps de référence et les prises de vue.
    /// Ligne prise un peu à l'intérieur avant un saut dans un virage : en l'air,
    /// le skieur sera porté vers l'extérieur.
    fileprivate func hold(_ line: Double, _ course: SkiCourse) -> Double {
        let lip = passed < course.gates.count ? course.gates[passed].jump.map { $0+SkiCourse.Ramp.length } : nil
        guard let lip = lip ?? course.bumps.first(where: { $0.distance > distance })?.distance, (0...35).contains(lip-distance) else { return line }
        let shift = course.bend(at: lip+10)*glide*glide/18
        return max(-0.75,min(0.75,line+max(-0.25,min(0.25,shift*0.6))))
    }

    /// Ligne la plus creuse quelques mètres devant, sans traverser toute la piste.
    func rut(_ course: SkiCourse) -> Double {
        var best = (cost: Double.infinity,line: 0.0)
        for k in -6...6 {
            let line = max(-0.6,min(0.6,lane+Double(k)*0.05))
            let rise = course.moguls?.height(distance+7,lane: line).rise ?? 0
            let cost = rise+0.25*abs(line-lane)+0.05*line*line
            if cost < best.cost { best = (cost,line) }
        }
        return best.line
    }

    mutating func pilot(_ course: SkiCourse, limit: Double) {
        brake = min(1,max(0,(glide-limit)*0.6))
        tuck = 0
        // En l'air, ne lancer aucune figure.
        if airborne { steer = 0; brake = 0; return }
        // Dans les bosses, suivre les creux.
        if course.moguls != nil { steer = steer(toward: rut(course)); return }
        // Sans porte devant, tenir le milieu de la piste dans ses virages.
        guard passed < course.gates.count else { steer = steer(toward: hold(0,course)); brake = 0; tuck = 1; return }
        steer = steer(toward: hold(Self.line(course,at: distance,next: passed,lead: 1.55),course))
        if let start = course.gates[passed].jump, distance > start-14, distance < start+SkiCourse.Ramp.length-1.2 { tuck = 1 }
        if course.bumps.contains(where: { distance > $0.distance-16 && distance < $0.distance-1.5 }) { tuck = 1 }
        // Hors slalom, un bon skieur reste groupé et ne se redresse à moitié que
        // dans les virages serrés, comme le joueur. Sans cela, l'or serait donné.
        // Il se relève sur la lèvre d'un tremplin ou d'une bosse : c'est l'appel.
        let lip = course.gates[passed].jump.map { abs(distance-$0-SkiCourse.Ramp.length) < 1.3 } ?? false
            || course.bumps.contains { distance >= $0.distance-1.5 && distance <= $0.distance }
        if [.giant,.superG,.downhill].contains(course.event), brake == 0 { tuck = lip ? 0 : abs(steer) < 0.55 ? 1 : 0.5 }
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
        // La dernière tentative vise chaque porte au plus court, en schuss.
        for limit in stride(from: 8.0,through: 40,by: 2) {
            if Task.isCancelled { return (0,0) }
            var round = SkiRound()
            round.avatar = style
            round.playing = true
            while round.playing {
                round.pilot(course,limit: limit)
                if limit == 40, !round.airborne, course.moguls == nil {
                    round.tuck = 1; round.brake = 0
                    if round.passed < course.gates.count { round.steer = round.steer(toward: round.hold(course.gates[round.passed].offset,course)) }
                }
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
