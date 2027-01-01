import Foundation
import simd

/// Discipline choisie. Les réglages de conduite sont des choix de jeu, pas des mesures.
enum SkiStyle: String, CaseIterable, Codable {
    case alpine, telemark, monoski, snowboard

    /// Accroche, vivacité du changement de carre, traînée, impulsion de saut, vitesse mini.
    var handling: (grip: Double, response: Double, drag: Double, pop: Double, push: Double) {
        switch self {
        case .alpine: (1,1,1,1.5,5)
        case .telemark: (0.95,0.86,1.03,1.2,5.5)
        case .monoski: (1.05,0.82,0.98,1.3,4.2)
        case .snowboard: (1.08,0.88,1.05,2.1,4)
        }
    }
    var singleDeck: Bool { self == .monoski || self == .snowboard }
}

/// Repère des skis en mètres, -Z vers les spatules.
struct SkiPose {
    typealias V = SIMD3<Float>
    var style = SkiStyle.alpine
    private(set) var turn: Float = 0
    // Télémark : +1 quand le ski gauche est devant, pour tourner à droite.
    private(set) var lead: Float = 0
    private(set) var compression: Float = 0.32
    private(set) var anticipation: Float = 0
    private(set) var counter: Float = 0
    private(set) var tuck: Float = 0
    private(set) var poleSide: Float = 0
    private(set) var poleAge: Float = 1
    // Dérapage d'entrée de virage, en radians : les skis pivotent avant de mordre.
    private(set) var slip: Float = 0
    private var previousLateral: Float = 0
    private var acceleration: Float = 0
    private var lastArc: Float = 0
    private var straightTime: Float = 0
    private var extensionPhase: Float = 0
    static let reach: Float = 0.19
    // Repère des skis par rapport à la neige. Les semelles sont 2 cm plus haut
    // que ce repère : elles entrent donc d'un peu plus d'un centimètre.
    static let clearance: Float = -0.032
    // Remontée du ski sur la carre, assez faible pour que le chant entre dans la neige.
    static let bite: Float = 0.006

    mutating func update(dt: Float, speed: Float, steering: Float, lateral: Float,
                         bend: Float, terrain: Float, distance: Float, tuck crouch: Float = 0) {
        guard dt > 0 else { return }
        let response = 1 - exp(-10 * dt)
        // Les skis peuvent encore traverser à gauche alors que le corps se
        // déplace déjà à droite. L'appui dépend de la courbure du virage.
        let change = (lateral-previousLateral)/dt
        previousLateral = lateral
        acceleration += (max(-1,min(1,change*0.68))-acceleration)*response
        let desire = 0.68*acceleration + 0.33*lateral + steering*0.44 + bend
        let desired = min(1,max(-1,desire))
        anticipation += (min(1,max(-1,steering*1.35 + bend + acceleration*0.45))-anticipation)*response
        counter += (atan2(lateral*9,max(6,speed))-counter)*(1-exp(-14*dt))
        tuck += (crouch-tuck)*(1-exp(-6*dt))
        poleAge += dt
        if abs(desired) < 0.085 { straightTime += dt } else { straightTime = 0 }
        if straightTime > 0.65 { lastArc = 0 }
        let intent = 0.68*anticipation + 0.32*desired
        if style != .snowboard, abs(intent) > 0.17, tuck < 0.4, poleAge > 0.62, intent*lastArc <= 0 {
            lastArc = intent > 0 ? 1 : -1
            poleSide = lastArc
            poleAge = 0
        }

        let old = turn
        turn += (desired-turn)*(1-exp(-4.6*dt))
        slip += (max(-0.17,min(0.17,(turn-old)/dt*0.075))-slip)*(1-exp(-9*dt))
        // Le changement de pied se fait pendant la transition, sans pause.
        lead += (tanh(turn*3.2)-lead)*(1-exp(-7*dt))
        let unloading = max(0,abs(old)-abs(turn))/dt
        extensionPhase += (min(1,unloading*0.38)-extensionPhase)*response
        let flex = 0.22 + speed*0.013 + abs(turn)*0.43 + max(-0.15,min(0.3,terrain)) + tuck*0.5
        let bumps = 0.026*sin(distance*0.44) + 0.015*sin(distance*0.93)
        compression += (min(1,max(0,flex+bumps-extensionPhase*0.23))-compression)*response
    }

    /// Prise de carre en radians, positive à droite.
    var edge: Float { turn*(style == .telemark ? 0.58 : 0.72) }

    /// Petites irrégularités de la neige damée sous un ski, en mètres.
    static func chop(_ distance: Float, _ x: Float) -> Float {
        0.0085*sin(distance*1.9+x*5)+0.0055*sin(distance*4.3-x*9+1)+0.003*sin(distance*8.9+x*17)
    }

    /// La jambe plie pour absorber ce que le ski encaisse. Le bassin ne bouge pas.
    static func absorb(_ side: Side, _ height: Float) -> Side {
        let ankle = side.ankle+V(0,height,0), out = side.knee-(side.ankle+side.hip)/2
        return Side(ski: side.ski+V(0,height,0),ankle: ankle,
                    knee: joint(from: side.hip,to: ankle,length: 0.454,lower: 0.432,direction: out),
                    hip: side.hip,shoulder: side.shoulder,elbow: side.elbow,hand: side.hand,tip: side.tip,heel: side.heel)
    }

    private func roll(_ v: V) -> V {
        let c = cos(edge), s = sin(edge)
        return [v.x*c+v.y*s,-v.x*s+v.y*c,v.z]
    }

    // En géant, viser un genou extérieur vers 120° et un genou intérieur vers
    // 90° au plus fort du virage. Le bassin entre dans la courbe et descend.
    var pelvis: V {
        let low = 0.951-compression*0.226-tuck*0.07, arc = turn*turn
        switch style {
        case .alpine:
            return [turn*0.53,low-arc*0.055,0.036+0.108*compression+tuck*0.05]
        case .telemark:
            return [turn*0.36,low-0.06*arc-0.115*abs(lead),0.03]
        case .monoski:
            return [turn*0.45,low-arc*0.085,0.04+0.11*compression+tuck*0.05]
        case .snowboard:
            // Côté talons, s'asseoir au-dessus de la carre. Côté pointes,
            // avancer les genoux et garder les hanches plus hautes.
            let heel = max(0,-turn), toe = max(0,turn)
            return [0.02-0.47*heel+0.43*toe-0.07*compression,low-0.03-0.17*heel-0.08*toe,0]
        }
    }

    // Résolution du triangle hanche-genou-cheville ou épaule-coude-poignet.
    static func joint(from a: V, to b: V, length: Float, lower: Float, direction: V) -> V {
        let distance = max(0.0001, simd_distance(a,b))
        let axis = (b-a)/distance
        let along = (length*length-lower*lower+distance*distance)/(2*distance)
        let offset = direction - axis*simd_dot(axis,direction)
        let radius = sqrt(max(0,length*length-along*along))
        return a + axis*along + offset*(radius/max(0.0001,simd_length(offset)))
    }

    struct Side {
        let ski, ankle, knee, hip, shoulder, elbow, hand, tip: V
        // Talon libre, en radians.
        var heel: Float = 0
    }

    private func ease(_ t: Float) -> Float {
        let u = min(1,max(0,t))
        return u*u*(3-2*u)
    }

    static let toe = V(0,0.05,-0.2), cuff = V(0,0.158,-0.025)

    /// Boîte relevée autour des orteils, comme une fixation de télémark.
    static func lifted(_ v: V, _ angle: Float) -> V {
        let d = v-toe, c = cos(angle), s = sin(angle)
        return toe+V(d.x,d.y*c+d.z*s,d.z*c-d.y*s)
    }

    private func rider(_ s: Float, shoulder: V) -> Side {
        // Regular : pied gauche devant, buste ouvert vers la spatule.
        let ski = V(0,0,s*0.27)
        let ankle = roll(V(-0.015,0.165,s*0.27))
        let hip = pelvis+V(0,0,s*0.105)
        let knee = Self.joint(from: hip,to: ankle,length: 0.454,lower: 0.432,direction: [1,0.1,s*0.42])
        let balance = turn*0.1
        let hand = shoulder+(V(0.2-balance,-0.2+0.06*abs(turn),s*0.36)*(1-tuck)+V(0.24,-0.3,s*0.06)*tuck)
        let elbow = Self.joint(from: shoulder,to: hand,length: 0.32,lower: 0.315,direction: [-0.25,-0.9,s*0.3])
        return Side(ski: ski,ankle: ankle,knee: knee,hip: hip,shoulder: shoulder,elbow: elbow,hand: hand,tip: hand+(hand-elbow)*0.3)
    }

    func side(_ s: Float, shoulder: V, planted: V? = nil) -> Side {
        if style == .snowboard { return rider(s,shoulder: shoulder) }
        let inside = max(0,turn*s)
        var heel: Float = 0
        let ski: V
        switch style {
        case .telemark:
            // Le ski extérieur passe devant. L'intérieur recule, talon levé.
            ski = V(s*(0.105+compression*0.02),0,lead*s*0.29)
            heel = 0.72*max(0,lead*s)
        case .monoski: ski = roll(V(s*0.078,0,0))
        default: ski = V(s*(0.154+compression*0.056),0,-turn*s*0.096)
        }
        let ankle = ski + roll(Self.lifted(Self.cuff,heel)) + V(0,abs(turn)*Self.bite,0)
        let hip = pelvis + V(s*0.112, -s*turn*0.032, -s*turn*0.032)
        let inward = style == .monoski ? -s*0.05 : s*0.045
        let knee = Self.joint(from: hip, to: ankle, length: 0.454, lower: 0.432,
                              direction: [turn*0.68+inward,0,-1])
        // Avancer le poignet intérieur, toucher la neige, laisser filer le
        // bâton vers l'arrière. Garder les mains en avant pendant tout l'arc.
        let age = s == poleSide ? poleAge : 1
        let flick = ease(age/Self.reach)*(1-ease((age-Self.reach)/0.31))
        let reach = ease(age/0.145)*(1-ease((age-0.145)/0.48))
        // Le coude reste souple. Le poignet fait pivoter la pointe vers
        // l’extérieur, devant la fixation, sans lever tout le bras.
        var hand = shoulder + V(s*(0.175+inside*0.055+reach*0.035),
                                -0.254+reach*0.11+inside*0.035, -0.345-reach*0.115)
        // Recherche de vitesse, mains jointes devant et bâtons sous les bras.
        hand += (shoulder+V(-s*0.06,-0.19,-0.44)-hand)*tuck
        hand.y = min(hand.y,1.076)
        let lift = max(0,hand.y+Self.clearance)
        let drop = min(lift,0.735+inside*0.085)*(1-flick)*(1-tuck*0.72)+lift*flick
        let radius = sqrt(max(0,1.22*1.22-drop*drop))
        let angle = 0.19+0.12*inside+0.64*flick
        var tip = hand + V(s*radius*sin(angle),-drop,radius*cos(angle))
        if let planted {
            let fromTip = hand-planted
            let corrected = planted + simd_normalize(fromTip)*1.22
            if simd_distance(corrected,shoulder) < 0.627 && simd_distance(hand,corrected) < 0.14 {
                tip = planted
                hand = corrected
            }
        }
        let elbow = Self.joint(from: shoulder, to: hand, length: 0.32, lower: 0.315,
                               direction: [s*0.42,-0.82,0.64])
        return Side(ski: ski, ankle: ankle, knee: knee, hip: hip, shoulder: shoulder,
                    elbow: elbow, hand: hand, tip: tip, heel: heel)
    }
}
