import SceneKit

/// Les skis gardent le contact avec la neige. Les segments des membres
/// sont placés entre les articulations calculées par SkiPose.
final class SkiRider {
    typealias V = SIMD3<Float>
    let root = SCNNode(), torso = SCNNode(), head = SCNNode()
    private let style: SkiStyle
    private let ink = UIColor(red: 0.035,green: 0.088,blue: 0.17,alpha: 1)
    private let shell, pant, trim: UIColor
    private let deck = SCNNode()
    private var sides = [Limb]()
    private var contact: V?
    private var previousAge: Float = 1
    private var lastAxis: V?
    // Neige arrachée : nuage léger et mottes, émis au ras du sol.
    private let drift = SCNNode(), cloud = SCNParticleSystem(), clods = SCNParticleSystem()
    private var bends = [Bend]()

    /// Partie de ski ou de planche courbée par l'appui.
    private struct Bend {
        let part: SCNNode
        // Ski concerné, ou 0 pour une planche unique.
        let side, z, height, pitch: Float
        // La semelle se courbe sur sa longueur, les spatules se relèvent d'un bloc.
        let whole: Bool
    }

    /// Chute en cours. `ground` est le repère de la neige sous le skieur.
    struct Tumble {
        let progress, side, speed: Float
        let ground: simd_float4x4

        static func ease(_ t: Float, _ a: Float, _ b: Float) -> Float {
            let u = max(0,min(1,(t-a)/(b-a)))
            return u*u*(3-2*u)
        }
        /// 1 au sol, 0 debout.
        var lying: Float { Self.ease(progress,0,0.16)*(1-Self.ease(progress,0.74,1)) }
        /// Écart des skis déchaussés, repris avant de repartir.
        var loose: Float { Self.ease(progress,0.02,0.34)*(1-Self.ease(progress,0.7,0.95)) }
    }

    private static let bowShader = """
    #pragma arguments
    float bow;
    float shift;
    #pragma body
    float along = _geometry.position.z+shift;
    _geometry.position.y += bow*along*along;
    """

    // Neige en mottes : relief irrégulier, effilé vers l'avant.
    private static let lumpShader = """
    float3 q = _geometry.position.xyz;
    float lump = 0.34*sin(q.z*11.0+q.x*7.0)+0.26*sin(q.z*23.0-q.x*13.0+1.7)+0.2*sin(q.x*19.0+q.z*41.0);
    float taper = smoothstep(-1.0,0.7,q.z);
    _geometry.position.y *= (0.72+0.5*lump)*(0.25+0.75*taper);
    _geometry.position.x *= (0.85+0.45*lump)*(0.35+0.65*taper);
    _geometry.normal = normalize(_geometry.normal+float3(0.55*lump,0.25,0.6*cos(q.z*23.0)));
    """

    private func flexible(_ part: SCNNode, _ side: Float = 0, whole: Bool = true) {
        if whole {
            (part.geometry as? SCNBox)?.lengthSegmentCount = 14
            part.geometry?.shaderModifiers = [.geometry: Self.bowShader]
            part.geometry?.setValue(part.simdPosition.z,forKey: "shift")
            part.geometry?.setValue(Float(0),forKey: "bow")
        }
        bends.append(Bend(part: part,side: side,z: part.simdPosition.z,height: part.simdPosition.y,pitch: part.eulerAngles.x,whole: whole))
    }

    /// Courbure de la semelle, et battement propre de la spatule.
    private func bow(_ side: Float, _ amount: Float, _ flap: Float) {
        for bend in bends where bend.side == side {
            if bend.whole { bend.part.geometry?.setValue(amount,forKey: "bow") }
            else {
                bend.part.simdPosition.y = bend.height+amount*bend.z*bend.z+(bend.z < 0 ? flap : flap*0.3)
                bend.part.eulerAngles.x = bend.pitch-atan(2*amount*bend.z)+(bend.z < 0 ? flap*3 : 0)
            }
        }
    }

    private struct Limb {
        let sign: Float
        let ski, boot, shin, thigh, knee, sleeve, forearm, hand, pole, basket: SCNNode
        let powder: SCNParticleSystem
        // Bourrelet de neige repoussé le long de la carre.
        let berm: SCNNode
    }

    private func node(_ parent: SCNNode, _ geometry: SCNGeometry, _ color: UIColor, _ position: V = .zero) -> SCNNode {
        let part = SCNNode(geometry: geometry)
        geometry.firstMaterial?.diffuse.contents = color
        geometry.firstMaterial?.lightingModel = .blinn
        geometry.firstMaterial?.specular.contents = UIColor(white: 0.13,alpha: 1)
        part.simdPosition = position
        parent.addChildNode(part)
        return part
    }

    @discardableResult
    private func block(_ parent: SCNNode, _ size: V, _ center: V, _ color: UIColor, _ radius: CGFloat) -> SCNNode {
        let shape = SCNBox(width: CGFloat(size.x), height: CGFloat(size.y), length: CGFloat(size.z), chamferRadius: radius)
        shape.chamferSegmentCount = 3
        return node(parent,shape,color,center)
    }

    // Sections elliptiques le long de l’axe du membre. Les normales sont
    // partagées entre anneaux pour conserver un contour rond en gros plan.
    @discardableResult
    private func sculpt(_ parent: SCNNode, _ color: UIColor, _ rings: [V], segments: Int = 20) -> SCNNode {
        var vertices = [SCNVector3](), normals = [SCNVector3](), indices = [Int32]()
        for (i,r) in rings.enumerated() {
            let d = rings[min(i+1,rings.count-1)] - rings[max(0,i-1)]
            for j in 0..<segments {
                let t = 2*Float.pi*Float(j)/Float(segments)
                let x = cos(t), z = sin(t)
                vertices.append(SCNVector3(x*r.x,r.y,z*r.z))
                let tangent = V(-z*r.x,0,x*r.z)
                let n = simd_normalize(simd_cross(V(x*d.x,d.y,z*d.z),tangent))
                normals.append(SCNVector3(n.x,n.y,n.z))
                if i > 0 {
                    let a = Int32((i-1)*segments+j), b = Int32((i-1)*segments+(j+1)%segments)
                    let k = Int32(segments)
                    indices += [a,a+k,b,b,a+k,b+k]
                }
            }
        }
        let geometry = SCNGeometry(sources:[.init(vertices:vertices),.init(normals:normals)],
                                   elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        return node(parent,geometry,color)
    }

    private func rod(_ color: UIColor, _ radius: CGFloat, _ top: CGFloat) -> SCNNode {
        if radius < 0.02 {
            return node(root,SCNCone(topRadius:top,bottomRadius:radius,height:1),color)
        }
        let a = Float(radius), b = Float(top)
        let part = sculpt(root,color,[
            [0.002,-0.535,0.002],[a*0.88,-0.49,a*0.92],[a,-0.415,a*1.04],
            [a*0.95,-0.35,a],[a*1.01,-0.31,a*1.01],[(a+b)*0.46,-0.16,(a+b)*0.5],
            [b*0.94,0.12,b*1.01],[b,0.32,b*1.04],[b*0.95,0.415,b],
            [b*0.68,0.52,b*0.72],[0.002,0.57,0.002]],segments:16)
        if color == shell {
            let cuff = node(part,SCNCylinder(radius:radius*1.018,height:0.096),ink,[0,-0.43,0])
            cuff.simdScale.z = 1.04
            _ = node(part,SCNCylinder(radius:radius*1.027,height:0.026),trim,[0,-0.375,0])
        }
        return part
    }

    /// Le fantôme reprend la silhouette, en bleu translucide et sans ombre.
    init(_ style: SkiStyle = .alpine, ghost: Bool = false) {
        self.style = style
        // Une tenue par discipline : course, forêt, rétro et street.
        let outfit: (UIColor,UIColor,UIColor) = switch style {
        case .alpine: (UIColor(red: 1,green: 0.235,blue: 0.035,alpha: 1),UIColor(red: 0.05,green: 0.17,blue: 0.29,alpha: 1),
                       UIColor(red: 0.84,green: 0.98,blue: 0.21,alpha: 1))
        case .telemark: (UIColor(red: 0.07,green: 0.46,blue: 0.33,alpha: 1),UIColor(red: 0.36,green: 0.25,blue: 0.17,alpha: 1),
                         UIColor(red: 1,green: 0.76,blue: 0.2,alpha: 1))
        case .monoski: (UIColor(red: 0.95,green: 0.1,blue: 0.5,alpha: 1),UIColor(red: 0.03,green: 0.5,blue: 0.62,alpha: 1),
                        UIColor(red: 1,green: 0.9,blue: 0.1,alpha: 1))
        case .snowboard: (UIColor(red: 0.42,green: 0.2,blue: 0.78,alpha: 1),UIColor(red: 0.2,green: 0.21,blue: 0.25,alpha: 1),
                          UIColor(red: 0.2,green: 0.92,blue: 0.85,alpha: 1))
        }
        shell = ghost ? UIColor(red: 0.2,green: 0.72,blue: 1,alpha: 1) : outfit.0
        pant = outfit.1
        trim = outfit.2
        defer {
            if ghost {
                root.opacity = 0.4
                root.enumerateChildNodes { node,_ in
                    node.castsShadow = false
                    node.removeAllParticleSystems()
                }
            }
        }
        root.addChildNode(torso)
        torso.addChildNode(head)
        sculpt(torso,pant,[[0.08,-0.086,0.093],[0.18,-0.038,0.158],[0.201,0.032,0.165],
                           [0.175,0.127,0.134],[0.01,0.15,0.01]])
        sculpt(torso,shell,[[0.16,0.06,0.12],[0.207,0.094,0.16],[0.196,0.14,0.146],
                            [0.205,0.164,0.156],[0.192,0.194,0.15],[0.214,0.31,0.17],
                            [0.245,0.421,0.166],[0.23,0.48,0.145],[0.151,0.545,0.125],[0.02,0.56,0.02]])
        block(torso,[0.395,0.07,0.322],[0,0.085,0],ink,0.033)
        let hood = sculpt(torso,shell,
                          [[0.10,0.433,0.08],[0.163,0.48,0.138],[0.17,0.53,0.162],[0.125,0.575,0.13]])
        hood.simdPosition.z = 0.042
        block(torso,[0.285,0.419,0.155],[0,0.313,0.19],ink,0.075)
        block(torso,[0.245,0.226,0.08],[0,0.28,0.24],pant,0.035)
        block(torso,[0.18,0.033,0.015],[0,0.34,0.282],trim,0.006)
        for sign: Float in [-1,1] {
            block(torso,[0.037,0.30,0.058],[sign*0.127,0.32,-0.119],ink,0.018)
            block(torso,[0.05,0.068,0.06],[sign*0.127,0.29,-0.137],trim,0.012)
        }
        let weave = UIColor(red:0.16,green:0.32,blue:0.44,alpha:1)
        let scarf = UIColor(red: 0.07,green: 0.15,blue: 0.24,alpha: 1)
        for side: Float in [-1,1] {
            block(torso,[0.024,0.21,0.018],[side*0.094,0.27,0.272],weave,0.007)
            block(torso,[0.033,0.044,0.022],[side*0.094,0.23,0.284],ink,0.008)
            block(torso,[0.028,0.066,0.047],[side*0.13,0.335,0.23],trim,0.009)
            block(head,[0.063,0.112,0.114],[side*0.138,-0.062,0.018],scarf,0.029)
        }
        block(torso,[0.112,0.022,0.014],[0,0.411,0.266],weave,0.006)
        block(head,[0.086,0.048,0.026],[0,-0.015,0.182],pant,0.01)
        head.simdPosition = [0,0.69,-0.05]
        let helmet = node(head, SCNSphere(radius: 0.166),ink)
        helmet.simdScale = [0.94,1.04,1.09]
        let strap = node(head,SCNCylinder(radius:0.16,height:0.048),trim,[0,-0.016,0])
        strap.simdScale.z = 1.155
        let visor = node(head,SCNSphere(radius:0.162),UIColor(red:0.025,green:0.31,blue:0.46,alpha:1),[0,-0.022,-0.084])
        visor.simdScale = [1,0.4,0.88]
        visor.geometry?.firstMaterial?.specular.contents = UIColor.white
        for sign: Float in [-1,1] {
            block(head,[0.018,0.017,0.125],[sign*0.051,0.158,0],pant,0.008)
        }
        block(head,[0.22,0.16,0.23],[0,-0.114,-0.016],scarf,0.069)

        let powderImage = UIGraphicsImageRenderer(size: CGSize(width: 32,height: 32)).image { output in
            let colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0.52).cgColor,
                          UIColor.white.withAlphaComponent(0).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),colors: colors,locations: [0,0.28,1]) {
                let center = CGPoint(x: 16,y: 16)
                output.cgContext.drawRadialGradient(gradient,startCenter: center,startRadius: 0,
                                                    endCenter: center,endRadius: 16,options: [])
            }
        }
        root.addChildNode(drift)
        for (system,life,size,fall) in [(cloud,1.15,0.34,-0.9),(clods,0.7,0.017,-9.0)] as [(SCNParticleSystem,CGFloat,CGFloat,Float)] {
            system.particleImage = powderImage
            system.blendMode = .alpha
            system.birthRate = 0
            system.particleLifeSpan = life
            system.particleLifeSpanVariation = life*0.35
            system.particleSize = size
            system.particleSizeVariation = size*0.6
            system.acceleration = SCNVector3(0,fall,0)
            drift.addParticleSystem(system)
        }
        cloud.particleColor = UIColor(red: 0.84,green: 0.91,blue: 1,alpha: 0.46)
        cloud.particleVelocity = 1.5
        cloud.particleVelocityVariation = 1.1
        cloud.spreadingAngle = 70
        cloud.dampingFactor = 1.6
        cloud.emitterShape = SCNSphere(radius: 0.35)
        let swell = CAKeyframeAnimation()
        swell.values = [0.5,1.5,2.6]
        let vanish = CAKeyframeAnimation()
        vanish.values = [0.0,0.7,0.35,0.0]
        vanish.keyTimes = [0,0.12,0.5,1]
        cloud.propertyControllers = [.size: SCNParticlePropertyController(animation: swell),
                                     .opacity: SCNParticlePropertyController(animation: vanish)]
        clods.particleColor = UIColor(red: 0.9,green: 0.94,blue: 1,alpha: 0.85)
        clods.particleVelocity = 3.1
        clods.particleVelocityVariation = 1.8
        clods.spreadingAngle = 42
        clods.emitterShape = SCNSphere(radius: 0.22)
        if style.singleDeck {
            root.addChildNode(deck)
            // Mono : une planche large, pieds côte à côte. Surf : pieds en travers.
            let wide: Float = style == .monoski ? 0.33 : 0.27, long: Float = style == .monoski ? 1.5 : 1.16
            let middle: Float = style == .monoski ? -0.12 : 0
            flexible(block(deck,[wide,0.03,long],[0,0.035,middle],ink,0.014))
            flexible(block(deck,[wide*0.93,0.008,long*0.96],[0,0.052,middle],shell,0.003))
            flexible(block(deck,[wide*0.2,0.01,long*0.94],[0,0.054,middle],trim,0.003))
            for end: Float in [-1,1] {
                let length: Float = style == .monoski && end > 0 ? 0.1 : 0.24
                let tip = SCNCylinder(radius: CGFloat(wide/2),height: 0.03)
                let round = node(deck,tip,trim,[0,0.035+(length > 0.2 ? 0.035 : 0),middle+end*(long/2+length*0.12)])
                round.simdScale.z = length/wide*2
                round.eulerAngles.x = length > 0.2 ? -end*0.3 : 0
                flexible(round,whole: false)
            }
        }
        for s: Float in [-1,1] {
            let ski = SCNNode(), boot = SCNNode()
            root.addChildNode(ski)
            root.addChildNode(boot)
            ski.isHidden = style.singleDeck
            let leather = style == .snowboard ? pant : style == .telemark ? trim : UIColor.white
            flexible(block(ski,[0.112,0.036,1.71],[0,0.038,-0.105],ink,0.015),s)
            let shovel = block(ski,[0.116,0.037,0.205],[0,0.065,-1.035],ink,0.016)
            shovel.eulerAngles.x = 0.3
            flexible(shovel,s,whole: false)
            flexible(block(ski,[0.114,0.035,0.22],[0,0.049,0.621],trim,0.015),s,whole: false)
            block(ski,[0.114,0.014,0.04],[0,0.061,0.46],.white,0.005)
            block(ski,[0.14,0.036,0.086],[0,0.102,0.205],weave,0.008)
            block(boot,[0.135,0.08,0.48],[0,0.071,0],ink,0.03)
            block(boot,[0.144,0.185,0.335],[0,0.17,-0.03],leather,0.06)
            block(boot,[0.16,0.16,0.19],[0,0.26,0],leather,0.04).eulerAngles.x = -0.23
            block(boot,[0.17,0.042,0.198],[0,0.273,0],shell,0.016)
            let snow = SCNNode()
            snow.simdPosition = [0,0.065,0.45]
            let spray = SCNParticleSystem()
            spray.particleImage = powderImage
            spray.blendMode = .alpha
            spray.birthRate = 0
            spray.particleLifeSpan = 0.5
            spray.particleLifeSpanVariation = 0.2
            spray.particleColor = UIColor(red: 0.8,green: 0.88,blue: 0.98,alpha: 0.72)
            spray.particleVelocity = 3.4
            spray.particleVelocityVariation = 1.6
            spray.particleSize = 0.085
            spray.particleSizeVariation = 0.05
            spray.spreadingAngle = 24
            spray.dampingFactor = 1.3
            spray.acceleration = SCNVector3(0,-5.5,0)
            // La gerbe s'ouvre puis se dissipe au lieu de disparaître d'un coup.
            let grow = CAKeyframeAnimation()
            grow.values = [0.35,1.3,2.5]
            let fade = CAKeyframeAnimation()
            fade.values = [0.0,0.75,0.34,0.0]
            fade.keyTimes = [0,0.1,0.55,1]
            spray.propertyControllers = [.size: SCNParticlePropertyController(animation: grow),
                                         .opacity: SCNParticlePropertyController(animation: fade)]
            snow.addParticleSystem(spray)
            if style.singleDeck {
                snow.simdPosition.x = s*0.1
                deck.addChildNode(snow)
            } else { ski.addChildNode(snow) }
            let mound = SCNSphere(radius: 1)
            mound.segmentCount = 40
            let berm = node(root,mound,UIColor(red: 0.8,green: 0.87,blue: 0.96,alpha: 1))
            mound.shaderModifiers = [.geometry: Self.lumpShader]
            mound.firstMaterial?.lightingModel = .lambert
            berm.isHidden = true
            berm.castsShadow = false
            let basket = node(root,SCNSphere(radius: 0.046),ink)
            basket.simdScale.y = 0.27
            let glove = node(root,SCNSphere(radius:0.077),ink)
            glove.simdScale = [0.94,1.22,1.07]
            _ = node(glove,SCNSphere(radius:0.039),pant,[-s*0.056,0.011,-0.036])
            block(glove,[0.113,0.024,0.135],[0,0.018,0],pant,0.012)
            for y: Float in [0.205,0.278] {
                block(boot,[0.162,0.02,0.205],[0,y,-0.026],ink,0.008)
                block(boot,[0.022,0.031,0.068],[s*0.079,y,-0.035],trim,0.007)
            }
            sides.append(Limb(sign: s, ski: ski, boot: boot, shin: rod(pant,0.076,0.091),
                              thigh: rod(pant,0.094,0.111), knee: node(root,SCNSphere(radius: 0.095),pant),
                              sleeve: rod(shell,0.076,0.094), forearm: rod(shell,0.062,0.077),
                              hand: glove,
                              pole: rod(ink,0.009,0.013), basket: basket, powder: spray, berm: berm))
            sides[sides.count-1].pole.isHidden = style == .snowboard
            basket.isHidden = style == .snowboard
        }
    }

    private func connect(_ part: SCNNode, _ start: V, _ end: V) {
        let delta = end-start
        let length = simd_length(delta)
        part.simdPosition = (start+end)*0.5
        part.simdScale.y = length + 0.028
        part.simdOrientation = simd_quatf(from: V(0,1,0),to: delta/length)
    }

    func settle() { contact = nil; lastAxis = nil }

    func apply(_ pose: SkiPose, moving: Bool, brake: Float, speed: Float, travel: Float = 0, tumble: Tumble? = nil, deep: Bool = false) {
        let turn = pose.turn
        let limp = tumble?.lying ?? 0
        // Les fixations alpines et de monoski libèrent. Télémark et surf restent aux pieds.
        let loose = style == .alpine || style == .monoski ? tumble?.loose ?? 0 : 0
        // Sous l'appui, la carre s'enfonce et la semelle prend l'arc du virage.
        let rise = abs(turn)*SkiPose.bite
        // Plus vite, la neige tape plus fort. Un ski chargé vibre moins.
        let shake = moving && tumble == nil ? min(1.5,speed/13) : 0
        let slide = simd_quatf(angle: moving ? -pose.slip*min(1,speed/8) : 0,axis: [0,1,0])
        func react(_ x: Float, _ load: Float) -> (height: Float, pitch: Float, flap: Float) {
            let k = shake*(1-0.45*load)
            let front = SkiPose.chop(travel+0.75,x), back = SkiPose.chop(travel-0.55,x)
            return (k*SkiPose.chop(travel,x),k*(front-back)/1.3,k*(SkiPose.chop(travel+1.1,x)-front)*1.1)
        }
        func arch(_ load: Float) -> Float { moving ? 0.006+0.032*load*min(1,speed/12)+0.014*brake : 0.002 }
        let whole = react(0,abs(turn))
        if style.singleDeck { bow(0,arch(abs(turn)),whole.flap) }
        torso.simdPosition = pose.pelvis
        // Les épaules restent ouvertes vers l’aval tandis que les skis pivotent.
        let vertical = root.simdOrientation.inverse.act([0,1,0])
        let grade = atan2(vertical.z,vertical.y)
        let pitch = 0.31 + 0.32*pose.compression - 0.62*grade*(1-pose.tuck) + 0.42*pose.tuck
        if style == .snowboard {
            // De profil, regard vers l'aval. Le buste se penche en avant pour
            // équilibrer la position assise côté talons.
            let heel = max(0,-turn), toe = max(0,turn)
            let fold = 0.16+0.34*pose.compression+0.42*heel-0.1*toe+0.3*pose.tuck
            let open = -1.12+0.35*pose.counter-0.16*turn
            torso.simdOrientation = simd_quatf(angle: 0.55*grade,axis: [1,0,0])
                * simd_quatf(angle: -0.30*turn-0.3*vertical.x,axis: [0,0,1])
                * simd_quatf(angle: open,axis: [0,1,0]) * simd_quatf(angle: -fold,axis: [1,0,0])
            head.simdOrientation = simd_quatf(angle: fold*0.75,axis: [1,0,0])
                * simd_quatf(angle: -open*0.86-0.22*pose.anticipation,axis: [0,1,0])
        } else {
            // Le buste s'incline moins que les jambes : c'est l'angulation.
            let tilt: Float = style == .telemark ? 0.18 : 0.27
            torso.eulerAngles = SCNVector3(-pitch*(style == .telemark ? 0.72 : 1),0.78*pose.counter-0.08*turn,-tilt*turn-0.45*vertical.x)
            head.eulerAngles = SCNVector3(pitch-0.14+0.30*grade,0.28*pose.counter-0.30*pose.anticipation,tilt*0.8*turn)
        }
        deck.simdOrientation = slide*simd_quatf(angle: -pose.edge,axis: [0,0,1])*simd_quatf(angle: whole.pitch,axis: [1,0,0])
        deck.simdPosition = [0,rise+whole.height,0]
        if let tumble, loose > 0 { release(deck,tumble,1,loose) }
        if pose.poleAge < previousAge || pose.poleAge > 0.58 { contact = nil; lastAxis = nil }
        defer { previousAge = pose.poleAge }
        for limb in sides {
            let s = limb.sign
            let shoulder = torso.simdPosition + torso.simdOrientation.act([s*0.215,0.445,0])
            // L'ancrage est exprimé dans le repère du monde. Le skieur passe
            // devant la pointe pendant le bref contact, puis libère le poignet.
            let active = pose.poleSide == s
            if active, previousAge < SkiPose.reach, pose.poleAge >= SkiPose.reach {
                let aim = pose.side(s, shoulder: shoulder)
                let foot = V(aim.tip.x,-SkiPose.clearance,aim.tip.z)
                contact = root.simdConvertPosition(foot,to: nil)
            }
            var planted: V?
            if active, let contact {
                let local = root.simdConvertPosition(contact,from: nil)
                if pose.poleAge-SkiPose.reach < 0.065 && local.z < 0.43 { planted = local }
                else { self.contact = nil }
            }
            var side = pose.side(s,shoulder: shoulder,planted: planted)
            let load = min(1,max(0,-turn*s)+brake*0.75)
            let jolt = style.singleDeck ? whole : react(s*0.17,load)
            side = SkiPose.absorb(side,jolt.height)
            if !style.singleDeck { bow(s,arch(load*0.8+abs(turn)*0.2),jolt.flap) }
            if let tumble, limp > 0 { side = flail(side,s,tumble,limp) }
            var tip = side.tip
            if active, let planted, simd_distance(planted,tip) > 0.01 { contact = nil }
            if active, contact != nil {
                lastAxis = tip-side.hand
            } else if active, let lastAxis, pose.poleAge < 0.58 {
                let k = min(1,max(0,(pose.poleAge-SkiPose.reach-0.04)/0.24))
                let axis = simd_normalize(lastAxis*(1-k)+(tip-side.hand)*k)
                tip = side.hand+axis*1.22
            }
            limb.ski.simdPosition = side.ski + V(0,rise,0)
            let carre = slide*simd_quatf(angle: -pose.edge,axis: [0,0,1])*simd_quatf(angle: jolt.pitch,axis: [1,0,0])
            if style == .snowboard {
                limb.boot.simdOrientation = carre*simd_quatf(angle: s < 0 ? -1.2 : -1.66,axis: [0,1,0])
                limb.boot.simdPosition = side.ski+V(0,rise,0)
            } else {
                limb.boot.simdOrientation = carre*simd_quatf(angle: -side.heel,axis: [1,0,0])
                limb.boot.simdPosition = limb.ski.simdPosition+carre.act(SkiPose.lifted(.zero,side.heel))
            }
            limb.ski.simdOrientation = carre*simd_quatf(angle: s*(limp > 0 ? 0 : brake)*0.24,axis: [0,1,0])
            if let tumble, limp > 0 {
                // Le pied suit la jambe, le ski suit le pied tant qu'il est fixé.
                let twist = simd_quatf(angle: limp*(0.5*s+0.5*sin(tumble.progress*19+s)),axis: [1,0,0])
                let held = limb.boot.simdOrientation
                limb.boot.simdOrientation = twist*held
                limb.boot.simdPosition = side.ankle-limb.boot.simdOrientation.act(SkiPose.cuff)
                limb.ski.simdOrientation = twist*limb.ski.simdOrientation
                limb.ski.simdPosition = limb.boot.simdPosition
                if loose > 0 { release(limb.ski,tumble,s,loose) }
            }
            limb.knee.simdPosition = side.knee
            limb.hand.simdPosition = side.hand
            connect(limb.shin,side.ankle,side.knee)
            connect(limb.thigh,side.knee,side.hip)
            connect(limb.sleeve,side.elbow,side.shoulder)
            connect(limb.forearm,side.hand,side.elbow)
            connect(limb.pole,tip,side.hand)
            limb.basket.simdPosition = tip + (side.hand-tip)*0.075
            limb.basket.simdOrientation = limb.pole.simdOrientation
            limb.hand.simdOrientation = limb.pole.simdOrientation
            let pressure = limp > 0 ? 0 : load
            let force = min(1.4,speed/15)
            limb.powder.birthRate = moving ? CGFloat((deep ? 190 : 12)*force+430*pressure*force) : 0
            limb.powder.particleVelocity = CGFloat(1.6+3.6*pressure*force)
            limb.powder.emittingDirection = SCNVector3(0.74*s,0.62,0.44)
            // La carre repousse la neige vers l'extérieur du virage.
            let outward: Float = turn > 0 ? -1 : 1
            let push = style.singleDeck ? (s > 0 ? abs(turn) : 0) : max(load,abs(turn)*0.55)
            let heap = moving && limp == 0 ? max(0,push-0.12)*min(1,speed/9)*(1+abs(pose.slip)*2.5) : 0
            limb.berm.isHidden = heap < 0.03
            if heap >= 0.03 {
                let beat = 1+0.16*sin(travel*3.1+s)+0.1*sin(travel*7.7)
                let half: Float = style == .monoski ? 0.16 : style == .snowboard ? 0.13 : 0.055
                let yaw = slide.act([outward*(half+0.03),0,0.28])
                limb.berm.simdPosition = [(style.singleDeck ? 0 : side.ski.x)+yaw.x,-SkiPose.clearance-0.012,(style.singleDeck ? 0 : side.ski.z)+yaw.z]
                limb.berm.simdOrientation = slide
                limb.berm.simdScale = [0.045+0.05*heap,(0.022+0.06*heap)*beat,0.42+0.2*heap]
            }
        }
        // Mottes sous le ski extérieur, puis nuage complet pendant la chute.
        let force = min(1.3,speed/14)
        if let tumble {
            drift.simdWorldTransform = tumble.ground
            let energy = limp*min(1.4,0.25+tumble.speed/9)*(1-tumble.progress)
            cloud.birthRate = moving ? CGFloat(100*energy) : 0
            clods.birthRate = moving ? CGFloat(620*energy) : 0
            clods.emittingDirection = SCNVector3(0.5*tumble.side,0.8,-0.5)
        } else {
            // La neige profonde vole même en ligne droite.
            let pressure = min(1,abs(turn)+brake*0.8+(deep ? 0.42 : 0))
            drift.simdPosition = [-turn*0.24,0.02,0.25]
            drift.simdOrientation = simd_quatf(angle: 0,axis: [0,1,0])
            cloud.birthRate = moving ? CGFloat(120*max(0,pressure-0.22)*force) : 0
            clods.birthRate = moving ? CGFloat(620*max(0,pressure-0.2)*force) : 0
            clods.emittingDirection = SCNVector3(-0.8*(turn < 0 ? -1 : 1),0.55,0.5)
        }
        cloud.emittingDirection = SCNVector3(0,1,0.2)
    }

    /// Membres relâchés : bras ouverts, jambes désaxées, genoux souples.
    private func flail(_ side: SkiPose.Side, _ s: Float, _ tumble: Tumble, _ limp: Float) -> SkiPose.Side {
        let t = tumble.progress*15
        // Rester près du corps du côté posé sur la neige.
        let open: Float = s == tumble.side ? 0.35 : 1
        var ankle = side.ankle+V(s*0.3*open,0.2+0.1*sin(t+s),-s*0.3+0.14*cos(t*0.8))*limp
        let leg = ankle-side.hip
        ankle = side.hip+leg*min(1,0.86/max(0.01,simd_length(leg)))
        let knee = SkiPose.joint(from: side.hip,to: ankle,length: 0.454,lower: 0.432,direction: [s*0.35*open,0,-1])
        let wide = side.shoulder+V(s*(0.16+0.36*open),0.16*sin(t*1.1+s*2)+0.06,-0.2+0.16*cos(t+s))
        var hand = side.hand+(wide-side.hand)*limp
        let arm = hand-side.shoulder
        hand = side.shoulder+arm*min(1,0.6/max(0.01,simd_length(arm)))
        let elbow = SkiPose.joint(from: side.shoulder,to: hand,length: 0.32,lower: 0.315,direction: [s*0.3,-0.7,0.6])
        let pole = simd_normalize(simd_normalize(side.tip-side.hand)*(1-limp*0.7)+V(s*0.5*open,0.15*sin(t),0.9)*limp*0.7)*simd_distance(side.tip,side.hand)
        return .init(ski: side.ski,ankle: ankle,knee: knee,hip: side.hip,shoulder: side.shoulder,
                     elbow: elbow,hand: hand,tip: hand+pole,heel: side.heel)
    }

    /// Ski déchaussé : il saute, pivote et glisse à plat sur la neige.
    private func release(_ part: SCNNode, _ tumble: Tumble, _ s: Float, _ k: Float) {
        let held = part.simdTransform
        let hop = 0.42*sin(Float.pi*min(1,tumble.progress/0.3))
        var flat = simd_float4x4(simd_quatf(angle: s*(1.1+1.5*k),axis: [0,1,0])*simd_quatf(angle: s*5*hop,axis: [0,0,1]))
        flat.columns.3 = [s*(0.35+0.75*k),0.01+hop,-0.35-s*0.55*k,1]
        let target = root.simdWorldTransform.inverse*tumble.ground*flat
        let near = held.columns.3, far = target.columns.3, blend = min(1,k*2.2)
        part.simdOrientation = simd_slerp(simd_quatf(held),simd_quatf(target),blend)
        let place = near+(far-near)*blend
        part.simdPosition = [place.x,place.y,place.z]
    }
}
