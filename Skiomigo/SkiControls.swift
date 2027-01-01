import Foundation

/// Des doigts posés sur l'écran à la consigne des skis. Tous les modes donnent
/// la même chose au moteur : un angle entre -1 et 1, un frein et un schuss.
/// Aucun ne lit la position des portes. Aucune dépendance à SwiftUI ni UIKit,
/// pour rejouer de vraies séquences de contacts dans les tests.
struct SkiControls {
    enum Mode: String, CaseIterable { case arrows, slide, stick, tilt, lanes }

    enum Sensitivity: String, CaseIterable {
        case soft, normal, direct
        var gain: Double {
            switch self { case .soft: 0.75; case .normal: 1; case .direct: 1.3 }
        }
    }

    enum Side: Int { case left = -1, right = 1 }
    enum Pedal { case brake, tuck }

    private enum Role { case side(Side), steer, pedal(Pedal), brake, lane }
    private struct Finger {
        let id: Int
        var role: Role
        // Origine du glissement. Elle suit le pouce au-delà de la butée.
        var anchor, place: (x: Double,y: Double)
        // Durée tenue, dans le temps de la simulation.
        var held = 0.0
        var lifted = false
        var swiped = false
    }

    var mode = Mode.arrows { didSet { if mode != oldValue { reset() } } }
    var sensitivity = Sensitivity.normal
    var width = 375.0
    var height = 600.0

    // Dans l'ordre de pose : le dernier est le plus récent.
    private var fingers = [Finger]()
    private(set) var steer = 0.0
    private(set) var braking = false
    // Temps écoulé sans tourner ni freiner.
    private var resting = 0.0
    private var overlap = 0.0
    private var leaving = 0.0
    private var turning = 0.0
    private var turned: Side?
    /// Côté du virage dérapé : une flèche tenue, puis l'autre pouce posé.
    private var drift: Side?
    private(set) var line = 0
    private(set) var used = false

    // MARK: Contacts

    mutating func began(_ id: Int, x: Double, y: Double) {
        fingers.removeAll { $0.id == id }
        fingers.append(Finger(id: id,role: role(x,y),anchor: (x,y),place: (x,y)))
        used = true
    }

    /// Un contact inconnu est adopté. Aucun doigt posé ne reste sans effet,
    /// même s'il a été posé pendant une pause ou un changement d'écran.
    mutating func moved(_ id: Int, x: Double, y: Double) {
        guard let i = fingers.firstIndex(where: { $0.id == id && !$0.lifted }) else { return began(id,x: x,y: y) }
        fingers[i].place = (x,y)
        switch fingers[i].role {
        case .side(let side):
            // Un seul pouce peut passer d'un côté à l'autre sans se lever.
            let past = (x-width/2)*Double(side.rawValue)
            if past < -18 { fingers[i].role = .side(side == .left ? .right : .left) }
        case .steer:
            let reach = Self.reach/sensitivity.gain
            fingers[i].anchor.x = min(x+reach,max(x-reach,fingers[i].anchor.x))
            // Dès que le pouce remonte, le frein se relâche.
            fingers[i].anchor.y = min(y+Self.pull,max(y-Self.pull,fingers[i].anchor.y))
        case .pedal:
            if let pedal = pedal(x,y,sticky: true) { fingers[i].role = .pedal(pedal) }
        case .lane:
            let dx = x-fingers[i].anchor.x, dy = y-fingers[i].anchor.y
            if dy > 30 && dy > abs(dx) { fingers[i].role = .brake; fingers[i].swiped = true }
            else if abs(dx) > abs(dy) {
                // Un balayage rapide arrive en un seul mouvement : compter tous ses crans.
                let way = dx > 0 ? 1.0 : -1.0
                while (x-fingers[i].anchor.x)*way >= (fingers[i].swiped ? 44 : 16) {
                    fingers[i].anchor.x += way*(fingers[i].swiped ? 44 : 16)
                    fingers[i].anchor.y = y
                    fingers[i].swiped = true
                    shift(Int(way))
                }
            }
        case .brake: break
        }
    }

    mutating func ended(_ id: Int) {
        guard let i = fingers.firstIndex(where: { $0.id == id && !$0.lifted }) else { return }
        if case .lane = fingers[i].role, !fingers[i].swiped { shift(fingers[i].place.x < width/2 ? -1 : 1) }
        // Un appui plus court qu'une image compte quand même pour une image.
        if fingers[i].held == 0 { fingers[i].lifted = true } else { fingers.remove(at: i) }
        promote()
    }

    mutating func cancelled(_ id: Int) {
        fingers.removeAll { $0.id == id }
        promote()
    }

    /// Oublier les contacts que le système n'annonce plus.
    mutating func keep(_ ids: Set<Int>) {
        let before = fingers.count
        fingers.removeAll { !$0.lifted && !ids.contains($0.id) }
        if fingers.count != before { promote() }
    }

    mutating func reset() {
        fingers.removeAll()
        rest()
    }

    /// Départ ou reprise. Un doigt déjà posé reste actif, mais part du neutre.
    mutating func rest() {
        steer = 0; braking = false; resting = 0; overlap = 0; leaving = 0; turning = 0; turned = nil; drift = nil
        for i in fingers.indices { fingers[i].anchor = fingers[i].place; fingers[i].held = 0 }
    }

    /// Nouvelle descente : la ligne du mode Arcade repart au centre.
    mutating func restart() { line = 0; used = false; rest() }

    private func role(_ x: Double, _ y: Double) -> Role {
        switch mode {
        case .arrows: return .side(x < width/2 ? .left : .right)
        case .slide: return fingers.contains { !$0.lifted } ? .brake : .steer
        case .stick:
            if let pedal = pedal(x,y,sticky: false) { return .pedal(pedal) }
            return .steer
        case .tilt: return .brake
        case .lanes: return .lane
        }
    }

    /// Les pédales restent près du bord droit, quelle que soit la largeur.
    static let pedals = 172.0
    private func pedal(_ x: Double, _ y: Double, sticky: Bool) -> Pedal? {
        guard sticky || x > width-min(Self.pedals,width*0.48) else { return nil }
        return x > width-min(Self.pedals,width*0.48)/2 ? .tuck : .brake
    }

    // Si le pouce qui dirige se lève, celui qui reste prend le relais depuis
    // sa position, sans à-coup.
    private mutating func promote() {
        guard mode == .slide, !fingers.contains(where: { if case .steer = $0.role { !$0.lifted } else { false } }),
              let i = fingers.firstIndex(where: { !$0.lifted }) else { return }
        fingers[i].role = .steer
        fingers[i].anchor = fingers[i].place
    }

    private mutating func shift(_ direction: Int) { line = min(1,max(-1,line+direction)) }

    // MARK: Consigne

    // Course du pouce jusqu'au plein angle, en points, identique partout.
    static let reach = 62.0
    static let pull = 84.0
    private static let brakeStart = 32.0
    // Chevauchement admis en passant d'un pouce à l'autre, avant de freiner.
    static let passing = 0.13
    // Virage déjà tenu quand le second pouce arrive : c'est un dérapage.
    static let carving = 0.32
    // Tolérance au lever des deux pouces après un freinage.
    static let leave = 0.09

    /// Réponse progressive autour du neutre, franche ensuite.
    static func curve(_ input: Double, dead: Double, power: Double) -> Double {
        let amount = min(1,max(0,(abs(input)-dead)/(1-dead)))
        return copysign(pow(amount,power),input)
    }

    /// Côté d'affichage : ce que le joueur tient réellement.
    func holds(_ side: Side) -> Bool {
        fingers.contains { if case .side(side) = $0.role { !$0.lifted } else { false } }
    }
    func presses(_ pedal: Pedal) -> Bool {
        fingers.contains { if case .pedal(pedal) = $0.role { !$0.lifted } else { false } }
    }
    /// Origine et position du pouce qui dirige.
    var thumb: (anchor: (x: Double,y: Double),place: (x: Double,y: Double))? {
        fingers.first { if case .steer = $0.role { !$0.lifted } else { false } }.map { ($0.anchor,$0.place) }
    }

    /// Une fois par image, avant le moteur.
    mutating func update(_ dt: Double, roll: Double? = nil, round: inout SkiRound) {
        let dt = min(0.1,max(0,dt))
        var brake = 0.0, tuck: Double?
        switch mode {
        case .arrows: brake = arrows(dt,angle: round.heading/SkiRound.widest(at: round.glide),quick: round.event == .slalom ? 1.5 : 1)
        case .slide, .stick:
            steer = 0
            if let thumb {
                let reach = Self.reach/sensitivity.gain
                steer = Self.curve((thumb.place.x-thumb.anchor.x)/reach,dead: 0.04,power: 1.25)
                if mode == .slide { brake = min(1,max(0,(thumb.place.y-thumb.anchor.y-Self.brakeStart)/(Self.pull-Self.brakeStart))) }
            }
            if mode == .slide { if fingers.contains(where: { if case .brake = $0.role { true } else { false } }) { brake = 1 } }
            else {
                brake = fingers.contains { if case .pedal(.brake) = $0.role { true } else { false } } ? 1 : 0
                tuck = brake == 0 && fingers.contains { if case .pedal(.tuck) = $0.role { true } else { false } } ? 1 : nil
            }
        case .tilt:
            steer = Self.curve((roll ?? 0)*sensitivity.gain,dead: 0.07,power: 1.2)
            brake = fingers.isEmpty ? 0 : 1
        case .lanes:
            steer = round.steer(toward: Double(line)*Self.step(round.event))
            if fingers.contains(where: { if case .brake = $0.role { true } else { false } }) { brake = 1 }
        }
        braking = brake > 0
        // Le skieur se groupe dès qu'il ne freine plus et reste en schuss dans
        // les grandes courbes. Seul un virage serré le redresse, jusqu'à moitié.
        resting = braking ? 0 : resting+dt
        round.steer = steer
        round.brake = brake
        // Au joystick, + groupe à fond, même en virage serré. Le lâcher sur la
        // lèvre d'un tremplin donne l'impulsion.
        round.tuck = tuck ?? (mode == .stick ? 0.7 : 1)*min(1,max(0,(resting-0.2)/0.35))*(1-0.5*min(1,max(0,(abs(steer)-0.55)/0.45)))
        for i in fingers.indices { fingers[i].held += max(dt,1e-6) }
        fingers.removeAll { $0.lifted }
    }

    static func step(_ event: SkiEvent) -> Double { event.amplitude*1.06 }

    /// Entrée visible dès la première image, plein angle après un appui long.
    /// Un appui normal corrige d'un mètre environ. Il ne traverse pas la piste.
    private mutating func arrows(_ dt: Double, angle: Double, quick: Double) -> Double {
        var left: Finger?, right: Finger?
        for finger in fingers {
            guard case .side(let side) = finger.role else { continue }
            if side == .left { left = finger } else { right = finger }
        }
        var side: Side?
        if let left, let right {
            overlap += dt
            // Les deux pouces posés ensemble freinent tout de suite. Sinon le
            // plus récent dirige : c'est un changement de pied rapide.
            if abs(left.held-right.held) < 0.055 || overlap > Self.passing { leaving = Self.leave }
            side = left.held < right.held ? .left : .right
            let first = left.held > right.held ? Side.left : .right
            if overlap > Self.passing, abs(left.held-right.held) > Self.carving { drift = first }
            if let drift, leaving > 0 {
                // Le premier pouce garde le virage, le second fait déraper.
                steer = Double(drift.rawValue)*min(1,max(abs(steer),0.3)+dt*0.7)
                turning = 0; turned = nil
                return 1
            }
            if leaving > 0 {
                // Freiner garde la traversée en cours, puis la referme peu à peu.
                // Le virage n'est donc pas perdu au moment de ralentir.
                if !braking { steer = angle }
                steer *= exp(-dt/0.8)
                turning = 0; turned = nil
                return 1
            }
        } else {
            overlap = 0
            let skidded = drift; drift = nil
            side = left != nil ? .left : right != nil ? .right : nil
            // Après un dérapage, le pouce resté posé reprend le virage carvé.
            if let skidded, side == skidded { leaving = 0; turned = skidded; turning = 0.3 }
            if leaving > 0 && side != nil { leaving -= dt; return 0 }
            leaving = 0
        }
        guard let side else { steer = 0; turning = 0; turned = nil; return 0 }
        if turned != side { turned = side; turning = 0 }
        // Skis courts de slalom : portes serrées, vitesse faible, entrée plus vive.
        let entry = min(0.5,0.3*sensitivity.gain*quick), ramp = 0.6/sensitivity.gain/quick
        let t = min(1,turning/ramp)
        steer = Double(side.rawValue)*(entry+(1-entry)*t*t*(3-2*t))
        turning += dt
        return 0
    }
}

/// Roulis par rapport à la tenue au départ, debout comme presque à plat.
struct SkiTilt {
    static let full = 17.0
    private var neutral: Double?
    private var smooth: Double?
    private var samples = [Double]()

    /// Angle du petit côté du téléphone avec l'horizontale, en degrés.
    static func roll(_ x: Double, _ y: Double, _ z: Double) -> Double { atan2(x,hypot(y,z))*180 / .pi }

    /// Filtre à fréquence variable : calme les tremblements à l'arrêt,
    /// presque sans retard pendant un vrai geste.
    mutating func read(_ angle: Double, dt: Double) {
        guard let old = smooth, dt > 0 else { smooth = angle; return }
        let speed = abs(angle-old)/dt
        let cutoff = 2.2+0.12*speed
        smooth = old+(angle-old)*(1-exp(-2 * .pi*cutoff*dt))
    }

    /// Moyenne de la tenue pendant le compte à rebours.
    mutating func settle() { if let smooth { samples.append(smooth); if samples.count > 45 { samples.removeFirst() } } }
    mutating func calibrate() {
        neutral = samples.isEmpty ? smooth : samples.reduce(0,+)/Double(samples.count)
        samples.removeAll()
    }

    var value: Double? {
        guard let neutral, let smooth else { return nil }
        return max(-1.4,min(1.4,(smooth-neutral)/Self.full))
    }
}
