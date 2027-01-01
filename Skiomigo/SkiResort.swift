import Foundation
import simd

/// Famille de dessin d'une remontée, d'après le type du plan du domaine.
enum LiftKind: CaseIterable {
    case chair, gondola, mixed, cableCar, drag, rope, carpet, rail

    init(_ raw: String?) {
        switch raw {
        case "gondola": self = .gondola
        case "mixed_lift": self = .mixed
        case "cable_car": self = .cableCar
        case "drag_lift", "t-bar", "platter", "j-bar": self = .drag
        case "rope_tow": self = .rope
        case "magic_carpet": self = .carpet
        case "funicular", "railway": self = .rail
        default: self = .chair
        }
    }

    /// Hauteur du câble au pylône, garde au sol, écart des pylônes et des véhicules.
    var height: Float { [.chair: 11,.gondola: 14,.mixed: 12,.cableCar: 26,.drag: 6.5,.rope: 1.1][self] ?? 0 }
    var clearance: Float { [.chair: 7,.gondola: 8,.mixed: 7.5,.cableCar: 12,.drag: 4.6,.rope: 0.7][self] ?? 0 }
    var span: Float { [.chair: 75,.gondola: 105,.mixed: 90,.cableCar: 420,.drag: 48,.rope: 30][self] ?? 0 }
    var gap: Float { [.chair: 27,.gondola: 62,.mixed: 34,.drag: 21][self] ?? 0 }
    var gauge: Float { [.chair: 2.7,.gondola: 2.9,.mixed: 2.8,.cableCar: 4.2,.drag: 1.1,.rope: 0.5][self] ?? 0 }
}

/// Modèle dessiné, d'après la fiche de l'appareil : constructeur, places, attache
/// et bulle. Sans fiche, un appareil neutre, sans prétendre à une marque.
struct LiftLook: Sendable {
    enum Maker: Sendable { case leitner, doppelmayr, poma, bartholet, gmm, montaz, other }
    var maker = Maker.other
    var seats = 4
    var detachable = false
    var bubble = false
    /// Distance entre deux véhicules, en mètres.
    var gap: Float = 21

    init() {}
    /// `length` : longueur de la ligne en mètres, pour en déduire la vitesse.
    init(_ facts: LiftFacts?, kind: LiftKind, length: Double = 0) {
        guard let facts else { return }
        // « tsd6-du-rouet-leitner-60 » : type, places et marque de remontees-mecaniques.net.
        let slug = facts.report ?? ""
        let brand = ((facts.maker ?? "")+" "+slug).lowercased()
        let list: [(String,Maker)] = [("leitner",.leitner),("doppelmayr",.doppelmayr),("garaventa",.doppelmayr),("bartholet",.bartholet),
                                     ("montaz",.montaz),("g.m.m",.gmm),("gmm",.gmm),("poma",.poma)]
        maker = list.first { brand.contains($0.0) }?.1 ?? .other
        let digits = slug.prefix(5).drop { !$0.isNumber }.prefix { $0.isNumber }
        seats = facts.occupancy ?? Int(digits) ?? 4
        detachable = facts.detachable ?? (slug.hasPrefix("tsd") || slug.hasPrefix("tcd"))
        bubble = facts.bubble ?? false
        if kind != .chair { return }
        seats = min(8,max(1,seats))
        let speed = facts.cairn?.speed ?? facts.duration.flatMap { $0 > 60 && length > 200 ? length/Double($0) : nil }
        if facts.detachable == nil, !detachable {
            // Une pince fixe ne dépasse guère 3 m/s. Sans vitesse connue, six
            // places et plus, ou une bulle, sont presque toujours débrayables.
            detachable = speed.map { $0 > 3.2 } ?? (seats >= 6 || bubble && seats >= 4)
        }
        // Écart réel entre deux sièges : vitesse et places, pour le débit annoncé.
        if let flow = facts.cairn?.up ?? facts.capacity.map(Double.init), flow > 300 {
            let pace = speed.map { min(7,max(1.5,$0)) } ?? (detachable ? 5 : 2.4)
            gap = Float(min(70,max(10,pace*3600*Double(seats)/flow)))
        } else { gap = detachable ? 36 : 21 }
    }
    /// Demi-largeur du siège et demi-voie, en mètres.
    var half: Float { 0.16+Float(seats)*0.25 }
    var gauge: Float { seats >= 6 ? 3.05 : seats >= 4 ? 2.6 : 2.1 }
}

/// Ce que la piste trouve à son arrivée.
enum FinishPlace {
    case wild, lift, front

    /// Deux départs de remontées à moins de 260 m font un front de neige.
    init(starts: Int) { self = starts >= 2 ? .front : starts == 1 ? .lift : .wild }
}

extension SkiWorld {
    /// Sol affiché et distance à l'axe de la piste.
    struct Ground {
        let height: (Float,Float) -> Float?
        let axis: (Float,Float) -> (distance: Float,center: MountainPoint,right: MountainPoint)?
        func clear(_ p: MountainPoint) -> Float { axis(p.x,p.z)?.distance ?? 100 }
    }

    private static let up = MountainPoint(0,1,0)

    /// Couleur stable d'une ligne sans livrée connue. La vraie livrée n'est pas dans le plan.
    private static func livery(_ name: String) -> WritableKeyPath<SkiWorld,Mesh> {
        let list: [WritableKeyPath<SkiWorld,Mesh>] = [\.cabins,\.blue,\.raceWhite,\.orange]
        return list[name.unicodeScalars.reduce(7) { ($0*31+Int($1.value))%9973 }%list.count]
    }

    /// Tracé, longueurs cumulées et position le long de la ligne.
    private struct Line {
        var points: [MountainPoint]
        private(set) var marks = [Float(0)]
        var length: Float { marks[marks.count-1] }
        init(_ points: [MountainPoint]) {
            self.points = points
            for i in points.indices.dropFirst() { marks.append(marks[i-1]+simd_distance(points[i-1],points[i])) }
        }
        func at(_ s: Float) -> (point: MountainPoint,along: MountainPoint) {
            let i = max(1,marks.firstIndex { $0 >= s } ?? marks.count-1)
            let a = points[i-1], b = points[i], t = max(0,min(1,(s-marks[i-1])/max(0.01,marks[i]-marks[i-1])))
            return (a+(b-a)*t,simd_normalize(b-a))
        }
    }

    /// Dessine les remontées du plan, puis renvoie les gares de départ.
    mutating func install(_ lifts: [(name: String,kind: LiftKind,look: LiftLook,path: [MountainPoint])],ground: Ground,
                          low: MountainPoint,high: MountainPoint) -> [MountainPoint] {
        var starts = [MountainPoint]()
        for lift in lifts {
            var path = [MountainPoint]()
            for p in lift.path where path.last.map({ simd_distance($0,p) > 1 }) ?? true { path.append(p) }
            guard path.count > 1, path.contains(where: { $0.x > low.x && $0.x < high.x && $0.z > low.z && $0.z < high.z })
                    || Self.crosses(path,low,high) else { continue }
            // La piste du jeu est plus large que la vraie : écarter les gares du damage.
            for i in [0,path.count-1] {
                guard let near = ground.axis(path[i].x,path[i].z), near.distance < 19 else { continue }
                var away = path[i]-near.center; away.y = 0
                if simd_length(away) < 0.5 { away = simd_cross(path[i == 0 ? 1 : path.count-2]-path[i],Self.up) }
                guard simd_length(away) > 0.01 else { continue }
                path[i] = MountainPoint(near.center.x,0,near.center.z)+simd_normalize(away)*19
            }
            let line = Line(path)
            guard line.length > 15, let first = ground.height(path[0].x,path[0].z),
                  let last = ground.height(path[path.count-1].x,path[path.count-1].z) else { continue }
            let foot = first <= last ? path[0]+Self.up*first : path[path.count-1]+Self.up*last
            starts.append(foot)
            let paint = Self.livery(lift.name)
            switch lift.kind {
            case .drag, .rope, .carpet:
                // Rien ne passe au ras de la neige en travers de la piste.
                let parts = Self.beside(path,ground)
                for part in parts { lift.kind == .carpet ? carpet(part,ground) : cable(part,lift.kind,lift.look,paint,ground) }
                for (p,d) in [parts.first?.at(0),parts.last.map { ($0.at($0.length).point,-$0.at($0.length).along) }].compactMap({ $0 }) {
                    guard ground.clear(p) > 15, let y = ground.height(p.x,p.z) else { continue }
                    station(p+Self.up*y,d,lift.kind,lift.look,paint)
                }
                continue
            case .rail: break
            default: cable(line,lift.kind,lift.look,paint,ground)
            }
            for end in [Float(0),line.length] {
                let (p,d) = line.at(end)
                guard ground.clear(p) > 15, let y = ground.height(p.x,p.z) else { continue }
                station(p+Self.up*y,end == 0 ? d : -d,lift.kind,lift.look,paint)
            }
        }
        return starts
    }

    /// Téléski, fil neige ou tapis : la piste du jeu est plus large que la vraie.
    /// Longer la piste à 18 m de l'axe, du côté où la ligne arrive, et couper la
    /// ligne là où elle traverse.
    private static func beside(_ path: [MountainPoint],_ ground: Ground) -> [Line] {
        let whole = Line(path), room: Float = 18
        let count = max(2,Int(whole.length/8))
        var parts = [[MountainPoint]](), part = [MountainPoint](), side: Float = 0
        func flank(_ p: MountainPoint) -> (Float,MountainPoint,MountainPoint)? {
            guard let near = ground.axis(p.x,p.z) else { return nil }
            let right = simd_normalize(MountainPoint(near.right.x,0,near.right.z)), away = p-near.center
            return (away.x*right.x+away.z*right.z >= 0 ? 1 : -1,MountainPoint(near.center.x,0,near.center.z),right)
        }
        func cut() { if part.count > 3 { parts.append(part) }; part = [] }
        for i in 0...count {
            var p = whole.at(whole.length*Float(i)/Float(count)).point
            p.y = 0
            if ground.clear(p) < room, let (now,center,right) = flank(p) {
                if side == 0 { side = now }
                p = center+right*side*room
                // Dans un lacet, l'écart peut tomber sur l'autre branche.
                if ground.clear(p) < room-3 { cut(); continue }
            } else if let (now,_,_) = flank(p) {
                if side != 0 && now != side { cut() }
                side = now
            } else { side = 0 }
            if let last = part.last, simd_distance(last,p) < 2 { continue }
            part.append(p)
        }
        cut()
        return parts.map { points in
            var soft = points
            for i in points.indices.dropFirst().dropLast() {
                let p = (points[i-1]+points[i]*2+points[i+1])/4
                if ground.clear(p) > room-2 { soft[i] = p }
            }
            return Line(soft)
        }.filter { $0.length > 30 }
    }

    private static func crosses(_ path: [MountainPoint],_ low: MountainPoint,_ high: MountainPoint) -> Bool {
        zip(path,path.dropFirst()).contains { a,b in
            (1..<16).contains { k in
                let p = a+(b-a)*Float(k)/16
                return p.x > low.x && p.x < high.x && p.z > low.z && p.z < high.z
            }
        }
    }

    private mutating func cable(_ line: Line,_ kind: LiftKind,_ look: LiftLook,_ paint: WritableKeyPath<SkiWorld,Mesh>,_ ground: Ground) {
        let gauge = kind == .chair ? look.gauge : kind.gauge, gap = kind == .chair ? look.gap : kind.gap
        // Pylônes hors de la piste : décaler, sinon allonger la portée.
        let count = max(1,Int((line.length/kind.span).rounded()))
        var marks = [Float(0)]
        for i in 1..<max(1,count) {
            let middle = line.length*Float(i)/Float(count)
            for shift in stride(from: Float(0),through: kind.span*0.4,by: 4) {
                if let s = [middle+shift,middle-shift].first(where: { ground.clear(line.at($0).point) > 14 }) {
                    marks.append(s); break
                }
            }
        }
        marks.append(line.length)
        marks.sort()
        func soil(_ s: Float) -> Float? { let p = line.at(s).point; return ground.height(p.x,p.z) }
        var tops = [Float]()
        for (i,s) in marks.enumerated() {
            guard let y = soil(s) else { return }
            let end = i == 0 || i == marks.count-1
            tops.append(y+(end ? min(kind.height,kind == .cableCar ? 9 : 5) : kind.height))
        }
        func droop(_ i: Int,_ t: Float) -> Float { 4*t*(1-t)*(marks[i+1]-marks[i])*(kind == .cableCar ? 0.035 : 0.018) }
        // Relever les appuis tant qu'une bosse ou la piste réduit la garde au sol.
        for _ in 0..<3 {
            for i in 0..<marks.count-1 {
                var missing: Float = 0
                for k in 1..<8 {
                    let t = Float(k)/8
                    let s = marks[i]+(marks[i+1]-marks[i])*t
                    guard let y = soil(s) else { continue }
                    // Au-dessus de la piste, laisser passer aussi la caméra.
                    let room = kind.clearance+(ground.clear(line.at(s).point) < 16 ? 3.5 : 0)
                    // Près d'une gare, la ligne descend normalement.
                    let margin = min(1,(i == 0 ? t : 1)*4)*min(1,(i == marks.count-2 ? 1-t : 1)*4)
                    missing = max(missing,y+room*margin-(tops[i]+(tops[i+1]-tops[i])*t-droop(i,t)))
                }
                if missing > 0 {
                    if i > 0 { tops[i] += missing }
                    if i+1 < marks.count-1 { tops[i+1] += missing }
                    if marks.count == 2 { tops[0] += missing; tops[1] += missing }
                }
            }
        }
        func rope(_ s: Float) -> MountainPoint {
            let i = min(marks.count-2,max(0,(marks.firstIndex { $0 >= s } ?? 1)-1))
            let t = (s-marks[i])/max(0.01,marks[i+1]-marks[i])
            return line.at(s).point+Self.up*(tops[i]+(tops[i+1]-tops[i])*t-droop(i,t))
        }
        for (i,s) in marks.enumerated() where i > 0 && i < marks.count-1 {
            let (p,d) = line.at(s), top = p+Self.up*tops[i], cross = simd_cross(d,Self.up)
            pylon(top,foot: p+Self.up*((soil(s) ?? tops[i]-kind.height)-2),d,cross,kind,gauge)
        }
        for i in 0..<marks.count-1 {
            let pieces = max(2,min(12,Int((marks[i+1]-marks[i])/18)))
            for k in 0..<pieces {
                let a = marks[i]+(marks[i+1]-marks[i])*Float(k)/Float(pieces), b = marks[i]+(marks[i+1]-marks[i])*Float(k+1)/Float(pieces)
                let ca = simd_cross(line.at(a).along,Self.up)*gauge, cb = simd_cross(line.at(b).along,Self.up)*gauge
                for side: Float in [-1,1] {
                    if kind == .cableCar {
                        for twin: Float in [-0.4,0.4] {
                            liftSteel.beam(rope(a)+ca*side+ca*twin*0.2,rope(b)+cb*side+cb*twin*0.2,0.06)
                        }
                    } else { liftSteel.beam(rope(a)+ca*side,rope(b)+cb*side,kind == .rope ? 0.03 : 0.05) }
                }
            }
        }
        if kind == .cableCar {
            for (share,side) in [(Float(0.38),Float(1)),(0.62,-1)] {
                let s = line.length*share, d = line.at(s).along
                bigCabin(rope(s)+simd_cross(d,Self.up)*gauge*side,d,paint)
            }
            return
        }
        guard gap > 0 else { return }
        for n in 0..<max(0,Int((line.length-24)/gap)) {
            for side: Float in [-1,1] {
                let s = 14+(Float(n)+(side > 0 ? 0 : 0.5))*gap
                guard s < line.length-12 else { continue }
                let d = line.at(s).along, p = rope(s)+simd_cross(d,Self.up)*gauge*side
                switch kind {
                case .drag: perch(p,d,soil(s) ?? p.y-5,loaded: side > 0 && n%3 != 1 && ground.clear(p) > 14)
                case .gondola: cabin(p,d,paint)
                case .mixed where n.isMultiple(of: 3): cabin(p,d,paint)
                default: chair(p,d,look,riders: side > 0 ? min(look.seats,[2,0,4,1,3][n%5]) : 0,fine: ground.clear(p) < 95)
                }
            }
        }
    }

    private mutating func pylon(_ top: MountainPoint,foot: MountainPoint,_ d: MountainPoint,_ cross: MountainPoint,_ kind: LiftKind,_ gauge: Float) {
        let up = Self.up, arm = cross*(gauge+0.5)
        pylons.append(foot)
        switch kind {
        case .rope:
            liftSteel.beam(foot,top+up*0.1,0.06)
        case .drag:
            liftLight.beam(foot,top+up*0.5,0.13)
            liftLight.beam(top-arm+up*0.3,top+arm+up*0.3,0.09)
            for side: Float in [-1,1] { liftSteel.beam(top+cross*gauge*side-d*0.5,top+cross*gauge*side+d*0.5,0.1) }
        case .cableCar:
            // Pylône en treillis.
            let spread: Float = 3.4
            var legs = [(MountainPoint,MountainPoint)]()
            for (x,z) in [(Float(-1),Float(-1)),(1,-1),(1,1),(-1,1)] {
                legs.append((foot+cross*x*spread+d*z*spread,top+cross*x*1.1+d*z*1.1))
            }
            for i in 0..<4 {
                let a = legs[i], b = legs[(i+1)%4]
                liftLight.beam(a.0,a.1,0.2)
                for k in 0..<5 {
                    let t = Float(k)/5, u = Float(k+1)/5
                    liftLight.beam(a.0+(a.1-a.0)*t,b.0+(b.1-b.0)*u,0.09)
                }
            }
            liftLight.beam(top-arm,top+arm,0.4)
        default:
            liftLight.beam(foot,top+up*0.9,kind == .gondola ? 0.48 : 0.36)
            liftLight.beam(top-arm+up*0.6,top+arm+up*0.6,0.2)
            // Trains de galets et passerelles.
            for side: Float in [-1,1] {
                let c = top+cross*gauge*side
                liftSteel.beam(c-d*1.7+up*0.16,c+d*1.7+up*0.16,0.14)
                liftSteel.beam(c+up*0.1,c+up*0.6,0.09)
            }
        }
    }

    /// Siège selon le constructeur : suspente, arceau, assises et repose-pieds.
    private mutating func chair(_ p: MountainPoint,_ d: MountainPoint,_ look: LiftLook,riders: Int,fine: Bool) {
        let up = Self.up, c = simd_cross(d,up), seat = p-up*3.1, half = c*look.half
        let beam = p-up*1.55-d*0.2
        // Pince, puis suspente droite ou en col de cygne.
        if fine { finishDark.beam(p-d*(look.detachable ? 0.35 : 0.15),p+d*(look.detachable ? 0.35 : 0.15),look.detachable ? 0.13 : 0.08) }
        switch look.maker {
        case .leitner, .poma, .bartholet:
            let elbow = p-up*0.75+d*0.22
            liftLight.beam(p,elbow,0.07); liftLight.beam(elbow,beam,0.08)
        default: liftLight.beam(p,beam,0.06)
        }
        // Cadre : caisson droit chez Doppelmayr, arceau arrondi chez Leitner,
        // Poma et Bartholet, boucle fine sur les anciens sièges fixes.
        let round: Float = switch look.maker { case .leitner, .poma, .bartholet: 0.34; case .montaz, .gmm: 0.5; default: 0.08 }
        let tube: Float = look.seats >= 6 ? 0.07 : look.maker == .montaz ? 0.04 : 0.05
        let frame: WritableKeyPath<SkiWorld,Mesh> = look.maker == .montaz ? \.finishDark : \.liftLight
        self[keyPath: frame].beam(beam-half*(1-round*0.5),beam+half*(1-round*0.5),look.maker == .doppelmayr ? 0.12 : tube)
        for side: Float in [-1,1] {
            let shoulder = beam+half*side*(1-round*0.5), hip = beam+half*side*1.04-up*(0.2+round*0.7)
            self[keyPath: frame].beam(shoulder,hip,tube)
            self[keyPath: frame].beam(hip,seat+half*side*1.04-d*0.2,tube)
            self[keyPath: frame].beam(seat+half*side*1.04-d*0.25,seat+half*side*1.04+d*0.35,tube)
        }
        // Assises : damier rouge et noir, rayures crème et marine, ou lattes sombres.
        let colors: [WritableKeyPath<SkiWorld,Mesh>] = switch look.maker {
        case .leitner, .bartholet: [\.red,\.finishDark]
        case .doppelmayr: [\.raceWhite,\.blue]
        case .poma: [\.blue,\.finishDark]
        default: [\.finishDark]
        }
        let places = fine ? look.seats : 1, tall: Float = look.seats >= 6 ? 0.95 : 0.7
        for i in 0..<places {
            let l = seat+half*(Float(i)*2/Float(places)-1), r = seat+half*(Float(i+1)*2/Float(places)-1)
            let low = colors[i%colors.count], high = look.maker == .leitner ? colors[(i+1)%colors.count] : low
            let back = l-d*0.28+up*0.08, backR = r-d*0.28+up*0.08, lean = up*tall-d*0.17
            self[keyPath: low].quad(l+d*0.24,r+d*0.24,backR,back)
            self[keyPath: low].quad(back,backR,backR+lean*0.55,back+lean*0.55)
            self[keyPath: high].quad(back+lean*0.55,backR+lean*0.55,backR+lean,back+lean)
            // Le dossier se voit surtout de derrière.
            finishDark.quad(backR-d*0.05,back-d*0.05,back+lean-d*0.05,backR+lean-d*0.05)
        }
        finishDark.beam(seat-half-up*0.06,seat+half-up*0.06,0.1)
        if fine {
            // Garde-corps, baissé si le siège est occupé. Repose-skis individuels.
            let bar = riders > 0 ? seat+d*0.52+up*0.34 : beam+d*0.35-up*0.1
            finishDark.beam(bar-half*0.96,bar+half*0.96,0.045)
            for i in 0..<look.seats where look.maker != .montaz || i.isMultiple(of: 2) {
                let x = bar+half*((Float(i)+0.5)*2/Float(look.seats)-1)
                let rest = riders > 0 ? x-up*0.95+d*0.08 : x+d*0.5-up*0.1
                liftSteel.beam(x,rest,0.025); liftSteel.beam(rest-c*0.13,rest+c*0.13,0.03)
            }
        }
        if look.bubble {
            // Bulle ouverte, rabattue au-dessus du siège.
            let tint: WritableKeyPath<SkiWorld,Mesh> = look.maker == .doppelmayr ? \.orange : \.blue
            let arc: [MountainPoint] = [beam-d*0.5-up*0.35,beam-d*0.45+up*0.15,beam+d*0.1+up*0.38,beam+d*0.6+up*0.22]
            for (a,b) in zip(arc,arc.dropFirst()) {
                self[keyPath: tint].quad(a-half,a+half,b+half,b-half); self[keyPath: tint].quad(b-half,b+half,a+half,a-half)
            }
        }
        let coats: [WritableKeyPath<SkiWorld,Mesh>] = [\.orange,\.blue,\.red]
        for i in 0..<riders {
            let x = seat+half*((Float(i)+0.5)*2/Float(look.seats)-1)+up*0.16
            self[keyPath: coats[(i+riders)%3]].beam(x-d*0.1,x-d*0.16+up*0.62,0.19)
            finishDark.beam(x-d*0.16+up*0.64,x-d*0.16+up*0.9,0.13)
            finishDark.beam(x+d*0.1,x+d*0.48-up*0.1,0.15)
            finishDark.beam(x+d*0.48-up*0.1,x+d*0.5-up*0.68,0.1)
            raceWhite.beam(x-d*0.35-up*0.76,x+d*1.15-up*0.74,0.05)
        }
    }

    /// Capot de gare : sections en travers, de l'avant à l'arrière.
    private mutating func hood(_ key: WritableKeyPath<SkiWorld,Mesh>,_ m: MountainPoint,_ d: MountainPoint,_ c: MountainPoint,
                               _ sections: [(x: Float,wide: Float,low: Float,high: Float)]) {
        let up = Self.up
        func ring(_ s: (x: Float,wide: Float,low: Float,high: Float)) -> [MountainPoint] {
            let tall = s.high-s.low
            return [(-1,0),(-0.96,0.5),(-0.62,0.9),(0,1),(0.62,0.9),(0.96,0.5),(1,0)].map { (x: Float,y: Float) in
                m+d*s.x+c*(s.wide*x)+up*(s.low+tall*y)
            }
        }
        for (a,b) in zip(sections,sections.dropFirst()) {
            let r = ring(a), q = ring(b)
            for i in 0..<r.count-1 { self[keyPath: key].quad(r[i],q[i],q[i+1],r[i+1]) }
            self[keyPath: key].quad(r[r.count-1],q[q.count-1],q[0],r[0])
        }
        for (s,flip) in [(sections[0],true),(sections[sections.count-1],false)] {
            let r = ring(s), o = m+d*s.x+up*(s.low+(s.high-s.low)*0.4)
            for i in 0..<r.count {
                let a = r[i], b = r[(i+1)%r.count]
                if flip { self[keyPath: key].triangle(o,a,b) } else { self[keyPath: key].triangle(o,b,a) }
            }
        }
    }

    private mutating func chairStation(_ p: MountainPoint,_ d: MountainPoint,_ c: MountainPoint,_ look: LiftLook,_ paint: WritableKeyPath<SkiWorld,Mesh>) {
        let up = Self.up, w = look.gauge
        guard look.detachable else {
            // Attache fixe : la grande poulie reste visible sous une charpente courte.
            let m = p+d*0.5
            liftLight.beam(m-up*2,m+up*4.5,0.42)
            for k in 0..<12 {
                let a = Float(k) * .pi/6, b = a + .pi/6
                finishDark.beam(m+up*4.7+(d*cos(a)+c*sin(a))*w,m+up*4.7+(d*cos(b)+c*sin(b))*w,0.11)
                if k.isMultiple(of: 3) { liftSteel.beam(m+up*4.7,m+up*4.7+(d*cos(a)+c*sin(a))*w,0.08) }
            }
            switch look.maker {
            case .gmm, .leitner, .bartholet:
                hood(\.finishDark,m,d,c,[(-2.6,1.2,5,5.6),(-1,2,5,6.5),(1.6,2,5,6.5),(3.2,1.3,5,5.7)])
            case .montaz:
                box(paint,m+up*5,m+up*5.9,d,c,[2.1,0.9],[2.1,0.9])
            default:
                box(\.liftLight,m+up*5,m+up*5.4,d,c,[2.8,1.6],[2.8,1.6])
                box(paint,m+up*5.4,m+up*6.3,d,c,[2.8,1.6],[2.2,1.1])
            }
            return
        }
        let m = p-d*2
        for x: Float in [-3.4,3.4] { liftLight.beam(m+d*x-up*2,m+d*x+up*4.4,0.42) }
        // Contour blanc où passent les sièges.
        box(\.liftLight,m+up*4.2,m+up*4.7,d,c,[6.6,w+0.2],[6.9,w+0.4])
        switch look.maker {
        case .leitner:
            // Coque sombre en goutte d'eau.
            hood(\.finishDark,m,d,c,[(-7.6,1.5,4.9,5.7),(-6.2,w*0.95,4.7,6.8),(-2,w+0.9,4.7,7.6),(3.5,w+0.8,4.7,7.3),(6.6,w*0.8,4.7,6.3),(7.6,1.2,4.9,5.5)])
        case .doppelmayr:
            // Long berceau vitré sous un toit cintré.
            box(\.finishDark,m+up*4.7,m+up*5.8,d,c,[7.4,w+0.7],[7.4,w+0.8])
            hood(paint,m,d,c,[(-7.8,w+1,5.8,7.3),(7.8,w+1,5.8,7.3)])
            for k in -3...3 { for side: Float in [-1,1] { liftLight.beam(m+d*Float(k)*2.3+c*side*(w+0.82)+up*4.7,m+d*Float(k)*2.3+c*side*(w+0.84)+up*5.8,0.07) } }
        case .poma:
            // Capot clair à bouts ronds et bandeau sombre.
            box(\.finishDark,m+up*4.7,m+up*5.3,d,c,[6.8,w+0.5],[6.9,w+0.6])
            hood(\.liftLight,m,d,c,[(-7.3,w*0.7,5.3,6),(-5.8,w+0.7,5.3,6.9),(5.8,w+0.7,5.3,6.9),(7.3,w*0.7,5.3,6)])
        case .bartholet:
            // Arêtes tendues, noir et rouge.
            box(\.finishDark,m+up*4.7,m+up*6.9,d,c,[7.6,w+0.5],[5.6,w*0.6])
            for side: Float in [-1,1] { red.beam(m-d*7.4+c*side*(w+0.5)+up*4.85,m+d*7.4+c*side*(w+0.5)+up*4.85,0.13) }
        default:
            box(\.liftLight,m+up*4.7,m+up*5.3,d,c,[6.9,w+0.4],[7.2,w+0.6])
            box(paint,m+up*5.3,m+up*6.6,d,c,[7.2,w+0.6],[5.4,w*0.6])
        }
    }

    private mutating func box(_ key: WritableKeyPath<SkiWorld,Mesh>,_ low: MountainPoint,_ high: MountainPoint,
                              _ d: MountainPoint,_ c: MountainPoint,_ a: SIMD2<Float>,_ b: SIMD2<Float>) {
        func ring(_ p: MountainPoint,_ r: SIMD2<Float>) -> [MountainPoint] {
            [p-d*r.x-c*r.y,p+d*r.x-c*r.y,p+d*r.x+c*r.y,p-d*r.x+c*r.y]
        }
        let l = ring(low,a), h = ring(high,b)
        for i in 0..<4 { let j = (i+1)%4; self[keyPath: key].quad(l[i],l[j],h[j],h[i]) }
        self[keyPath: key].quad(h[0],h[1],h[2],h[3])
        self[keyPath: key].quad(l[3],l[2],l[1],l[0])
    }

    private mutating func cabin(_ p: MountainPoint,_ d: MountainPoint,_ paint: WritableKeyPath<SkiWorld,Mesh>) {
        let up = Self.up, c = simd_cross(d,up), top = p-up*1.7
        liftSteel.beam(p-d*0.4,p+d*0.4,0.12)
        liftSteel.beam(p,top,0.08)
        // Bas de caisse, bandeau vitré puis toit, chacun plus étroit aux bouts.
        box(paint,top-up*2.25,top-up*1.35,d,c,[0.8,0.72],[1.06,0.95])
        box(\.finishDark,top-up*1.35,top-up*0.42,d,c,[1.04,0.93],[0.94,0.84])
        box(paint,top-up*0.42,top,d,c,[0.97,0.87],[0.6,0.52])
        for side: Float in [-1,1] {
            for x: Float in [-1,1] {
                self[keyPath: paint].beam(top-up*1.35+d*x*1.02+c*side*0.91,top-up*0.42+d*x*0.93+c*side*0.83,0.06)
            }
            liftSteel.beam(top-up*1.75+c*side*1.0-d*0.5,top-up*1.05+c*side*1.0-d*0.5,0.09)
        }
    }

    private mutating func bigCabin(_ p: MountainPoint,_ d: MountainPoint,_ paint: WritableKeyPath<SkiWorld,Mesh>) {
        let up = Self.up, c = simd_cross(d,up), top = p-up*4.6
        liftSteel.beam(p-d*2.4,p+d*2.4,0.22)
        for x: Float in [-1,1] { liftSteel.beam(p+d*x*0.5,top+d*x*1.9,0.12) }
        box(paint,top-up*3.1,top-up*1.9,d,c,[3.1,1.5],[3.3,1.7])
        box(\.finishDark,top-up*1.9,top-up*0.5,d,c,[3.28,1.68],[3.2,1.6])
        box(\.liftLight,top-up*0.5,top,d,c,[3.3,1.7],[2.9,1.3])
        for k in -2...2 {
            for side: Float in [-1,1] {
                self[keyPath: paint].beam(top-up*1.9+d*Float(k)*1.5+c*side*1.7,top-up*0.5+d*Float(k)*1.5+c*side*1.63,0.07)
            }
        }
    }

    private mutating func perch(_ p: MountainPoint,_ d: MountainPoint,_ soil: Float,loaded: Bool) {
        let up = Self.up
        guard loaded else {
            liftSteel.beam(p,p-up*2.1,0.03)
            finishDark.beam(p-up*2.1,p-up*2.25,0.2)
            return
        }
        // Skieur tiré par la perche.
        var feet = p-d*2.6; feet.y = soil+0.05
        liftSteel.beam(p,feet+up*0.85,0.03)
        person(feet,d,coat: abs(Int(p.x*3))%4)
        for side: Float in [-0.14,0.14] {
            let c = simd_cross(d,up)*side
            raceWhite.beam(feet+c-d*0.75,feet+c+d*0.85,0.045)
        }
    }

    private mutating func carpet(_ line: Line,_ ground: Ground) {
        let up = Self.up, steps = max(1,Int(line.length/5))
        for k in 0..<steps {
            let a = line.at(line.length*Float(k)/Float(steps)), b = line.at(line.length*Float(k+1)/Float(steps))
            guard ground.clear(a.point) > 13, ground.clear(b.point) > 13,
                  let ya = ground.height(a.point.x,a.point.z), let yb = ground.height(b.point.x,b.point.z) else { continue }
            let p = a.point+up*(ya+0.22), q = b.point+up*(yb+0.22), c = simd_cross(a.along,up)
            finishDark.quad(p-c*0.45,p+c*0.45,q+c*0.45,q-c*0.45)
            for side: Float in [-1,1] { liftLight.beam(p+c*side*0.56,q+c*side*0.56,0.13) }
            if k%4 == 1 { person(p,a.along,coat: k/4%4) }
        }
    }

    private mutating func station(_ p: MountainPoint,_ d: MountainPoint,_ kind: LiftKind,_ look: LiftLook,_ paint: WritableKeyPath<SkiWorld,Mesh>) {
        let up = Self.up, flat = simd_normalize(MountainPoint(d.x,0,d.z)), c = simd_cross(flat,up)
        switch kind {
        case .rope, .carpet:
            hut(p+c*3.2,flat,c,paint)
        case .drag:
            liftLight.beam(p-up*2,p+up*5.4,0.2)
            box(paint,p+up*4.7,p+up*5.3,flat,c,[1.5,1.3],[1.3,1.1])
            hut(p+c*4,flat,c,paint)
        case .chair, .mixed:
            chairStation(p,flat,c,look,paint)
            hut(p+c*6.2-flat*2,flat,c,paint)
        case .gondola, .cableCar, .rail:
            let big: Float = kind == .cableCar ? 1.35 : 1, m = p-flat*4*big
            box(\.timber,m-up*6,m+up*3.1*big,flat,c,[8*big,5.6*big],[8*big,5.6*big])
            box(\.finishDark,m+up*3.1*big,m+up*6.2*big,flat,c,[7.8*big,5.4*big],[7.8*big,5.4*big])
            for k in -3...3 {
                for side: Float in [-1,1] {
                    liftLight.beam(m+flat*Float(k)*2.5*big+c*side*5.45*big+up*3.1*big,m+flat*Float(k)*2.5*big+c*side*5.45*big+up*6.2*big,0.1)
                }
            }
            box(paint,m+up*6.2*big,m+up*6.8*big,flat,c,[9*big,6.5*big],[9*big,6.5*big])
            box(\.roofs,m+up*6.8*big,m+up*7.3*big,flat,c,[8.9*big,6.4*big],[8.3*big,5.8*big])
        }
    }

    /// Cabane du conducteur.
    private mutating func hut(_ p: MountainPoint,_ d: MountainPoint,_ c: MountainPoint,_ paint: WritableKeyPath<SkiWorld,Mesh>) {
        let up = Self.up
        box(\.timber,p-up*2.5,p+up*1.2,d,c,[1.3,1.1],[1.3,1.1])
        box(\.finishDark,p+up*1.2,p+up*2,d,c,[1.26,1.06],[1.26,1.06])
        box(paint,p+up*2,p+up*2.2,d,c,[1.6,1.4],[1.6,1.4])
        box(\.roofs,p+up*2.2,p+up*2.42,d,c,[1.56,1.36],[1.3,1.1])
    }

    private mutating func person(_ p: MountainPoint,_ d: MountainPoint,coat: Int,cheer: Bool = false) {
        let up = Self.up, c = simd_cross(d,up)
        let coats: [WritableKeyPath<SkiWorld,Mesh>] = [\.red,\.blue,\.orange,\.raceWhite]
        finishDark.beam(p-up*0.3,p+up*0.85,0.15)
        self[keyPath: coats[coat%4]].beam(p+up*0.82,p+up*1.45,0.22)
        timber.beam(p+up*1.47,p+up*1.66,0.11)
        self[keyPath: coats[(coat+1)%4]].beam(p+up*1.66,p+up*1.8,0.13)
        guard cheer else { return }
        for side: Float in [-1,1] { self[keyPath: coats[coat%4]].beam(p+up*1.38+c*side*0.24,p+up*1.95+c*side*0.4,0.06) }
    }

    // MARK: Arrivée

    /// Arrivée selon le lieu : portique seul en pleine montagne, départ de
    /// remontée, ou front de neige avec public, terrasse et chalets.
    mutating func finish(_ place: FinishPlace,line: Frame,runout: [Frame],approach: [Frame],ground: Ground,
                         stations: [MountainPoint],built: Bool) {
        let up = Self.up
        gantry(place,line)
        guard runout.count > 4, let end = runout.last else { return }
        var ahead = end.center-runout[runout.count-4].center; ahead.y = 0
        guard simd_length(ahead) > 0.1 else { return }
        ahead = simd_normalize(ahead)
        func soil(_ p: MountainPoint) -> MountainPoint? { ground.height(p.x,p.z).map { MountainPoint(p.x,$0,p.z) } }
        // Barrières en entonnoir de part et d'autre de la ligne.
        let lane = (place == .wild ? [] : approach)+runout
        let colors: [WritableKeyPath<SkiWorld,Mesh>] = place == .front ? [\.red,\.raceWhite,\.blue,\.raceWhite] : [\.orange,\.raceWhite]
        for side in [-1.0,1.0] {
            for i in 1..<lane.count {
                let a = lane[i-1].lane(side*1.25)+up*0.1, b = lane[i].lane(side*1.25)+up*0.1
                if place == .wild && !i.isMultiple(of: 3) { continue }
                // Dans un virage serré, l'intérieur se replie sur la piste.
                guard ground.clear(a) > 10.2, ground.clear(b) > 10.2 else { continue }
                self[keyPath: colors[i/2%colors.count]].quad(a+up*0.2,b+up*0.2,b+up*1.05,a+up*1.05)
                liftSteel.beam(a-up*0.4,a+up*1.15,0.035)
            }
        }
        // Matelas au bout de l'aire d'arrêt.
        for k in 0..<12 {
            let x = -1.2+Double(k)*0.2
            self[keyPath: colors[k%colors.count]].beam(end.lane(x)+up*0.5,end.lane(x+0.2)+up*0.5,0.5)
        }
        let crowd = place == .front ? 46 : place == .lift ? 14 : 3
        for n in 0..<crowd {
            let side = n.isMultiple(of: 2) ? -1.0 : 1.0, row = Double(n/2%3)
            let f = lane[min(lane.count-1,(n*7+n/5)%lane.count)]
            let p = f.lane(side*(1.34+row*0.11+Double(n%4)*0.012))
            guard ground.clear(p) > 10.8, let p = soil(p) else { continue }
            let look = (line.center+ahead*4)-p
            person(p,simd_normalize(MountainPoint(look.x,0,look.z)),coat: n*5/3,cheer: n%3 == 0)
        }
        guard place != .wild else { return }
        func free(_ p: MountainPoint,_ room: Float) -> Bool {
            ground.clear(p) > room && !stations.contains { hypot($0.x-p.x,$0.z-p.z) < room+9 }
        }
        func spot(_ along: Float,_ aside: Float,_ room: Float,_ drop: Float = 13) -> MountainPoint? {
            let p = end.center+ahead*along+simd_normalize(MountainPoint(end.right.x,0,end.right.z))*aside
            guard free(p,room), let q = soil(p), abs(q.y-end.center.y) < drop else { return nil }
            return q
        }
        let side: Float = (spot(4,24,15) != nil) ? 1 : -1
        if let p = spot(4,24*side,15) { terrace(p,ahead,ground,large: place == .front) }
        for k in 0..<(place == .front ? 9 : 3) {
            guard let p = spot(-16+Float(k)*2.2,-17.5*side,15) else { continue }
            rack(p,ahead)
        }
        guard place == .front else { return }
        for k in 0..<8 {
            guard let p = spot(6,Float(k)*4-14,0) else { continue }
            liftLight.beam(p-up,p+up*7,0.06)
            let cloth = simd_normalize(MountainPoint(end.right.x,0,end.right.z))*1.1
            self[keyPath: colors[k%colors.count]].quad(p+up*6.8,p+up*6.6+cloth,p+up*3.9+cloth,p+up*4)
        }
        // Chalets illustratifs, seulement là où le vrai décor n'est pas connu.
        guard !built else { return }
        let turn = atan2(ahead.z,ahead.x)
        for (k,slot) in [(30,-9),(33,12),(26,-31),(28,33),(52,-22),(55,2),(50,25),(12,-46),(14,48),(74,-10),(72,15)].enumerated() {
            guard let p = spot(Float(slot.0),Float(slot.1),17,26) else { continue }
            let wide = Float([13,16,11,14][k%4]), tall = Float([7.5,10.5,6,9][(k*3+1)%4])
            chalet(p,[wide,Float([10,12,9][k%3]),turn+Float(k%3)*0.14-0.14],tall,detailed: true)
        }
    }

    private mutating func gantry(_ place: FinishPlace,_ f: Frame) {
        guard length > 45 else { return }
        let up = Self.up
        for side in [-1.0,1.0] {
            let foot = f.lane(side*0.99)
            switch place {
            case .wild: timber.beam(foot-up*0.5,foot+up*4.5,0.13)
            case .lift: liftLight.beam(foot-up*0.5,foot+up*4.7,0.2); red.beam(foot,foot+up*1.5,0.27)
            case .front:
                finishDark.beam(foot,foot+up*4.85,0.18)
                red.beam(foot,foot+up*1.6,0.24)
            }
        }
        func band(_ key: WritableKeyPath<SkiWorld,Mesh>,_ a: Double,_ b: Double,_ low: Float,_ high: Float) {
            self[keyPath: key].quad(f.lane(a)+up*low,f.lane(b)+up*low,f.lane(b)+up*high,f.lane(a)+up*high)
        }
        switch place {
        case .wild:
            band(\.red,-0.99,0.99,3.7,4.4)
            band(\.raceWhite,-0.99,0.99,3.52,3.7)
        case .lift:
            band(\.red,-0.99,-0.5,3.7,4.6); band(\.raceWhite,-0.5,0.5,3.7,4.6); band(\.red,0.5,0.99,3.7,4.6)
            for k in 0..<10 where k.isMultiple(of: 2) {
                band(\.finishDark,-0.5+Double(k)*0.1,-0.4+Double(k)*0.1,3.7,4.15)
                band(\.finishDark,-0.4+Double(k)*0.1,-0.3+Double(k)*0.1,4.15,4.6)
            }
        case .front:
            for column in 0..<36 {
                let x = Double(column)*0.055-0.99
                for row in 0..<2 {
                    let low = 3.85+Float(row)*0.495
                    band((row+column).isMultiple(of: 2) ? \.finishDark : \.raceWhite,x,x+0.055,low,low+0.495)
                }
            }
        }
    }

    private mutating func terrace(_ p: MountainPoint,_ d: MountainPoint,_ ground: Ground,large: Bool) {
        let up = Self.up, c = simd_cross(d,up), deck = p+up*0.7
        box(\.timber,deck-up*5,deck,d,c,[large ? 8 : 4,4.5],[large ? 8 : 4,4.5])
        for i in 0..<(large ? 6 : 2) {
            let q = p+d*(Float(i%3)*4.6-(large ? 4.6 : 2))+c*(i < 3 ? -2 : 2)+up*0.7
            liftSteel.beam(q,q+up*2.5,0.05)
            let tint: WritableKeyPath<SkiWorld,Mesh> = i.isMultiple(of: 2) ? \.orange : \.red
            box(tint,q+up*2.15,q+up*2.65,d,c,[1.5,1.5],[0.08,0.08])
            timber.beam(q+up*0.72,q+up*0.8,0.5)
            person(q+d*0.9,-d,coat: i); person(q-d*0.9,d,coat: i+2)
        }
    }

    private mutating func rack(_ p: MountainPoint,_ d: MountainPoint) {
        let up = Self.up
        timber.beam(p-d+up*0.9,p+d+up*0.9,0.05)
        for side: Float in [-1,1] { timber.beam(p+d*side-up*0.4,p+d*side+up*0.95,0.05) }
        let paints: [WritableKeyPath<SkiWorld,Mesh>] = [\.red,\.blue,\.orange,\.raceWhite]
        for k in 0..<5 {
            let q = p+d*(Float(k)*0.38-0.76), lean = simd_cross(d,up)*0.22
            self[keyPath: paints[(k+Int(abs(p.x)))%4]].beam(q-lean,q+up*1.75+lean*0.4,0.05)
        }
    }
}
