import SwiftUI
import SceneKit

/// Vue du jeu à l'écran. Tout le dessin est dans SkiShot, partagé avec les vidéos.
struct SkiScene: UIViewRepresentable {
    let world: SkiWorld
    let round: SkiRound
    let sky: SkiSky
    var ghost: SkiGhost?
    // Présentation du skieur avant le départ.
    var showcase = false
    typealias Rig = SkiShot.Rig

    private var shot: SkiShot { SkiShot(world: world,round: round,sky: sky,ghost: ghost,showcase: showcase) }

    func makeCoordinator() -> Rig { Rig() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.preferredFramesPerSecond = 60
        view.antialiasingMode = .multisampling2X
        view.contentScaleFactor = min(2,view.contentScaleFactor)
        #if DEBUG
        view.showsStatistics = UserDefaults.standard.bool(forKey: "previewStats")
        #endif
        view.scene = shot.build(context.coordinator)
        view.pointOfView = context.coordinator.camera
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        view.isPlaying = round.playing
        let pace = SkiClock.framesPerSecond
        if view.preferredFramesPerSecond != pace { view.preferredFramesPerSecond = pace }
        if let scene = view.scene { shot.update(context.coordinator,scene) }
    }
}

/// Une image du jeu : décor, skieur, lumière et caméra.
struct SkiShot {
    let world: SkiWorld
    let round: SkiRound
    let sky: SkiSky
    var ghost: SkiGhost?
    // Présentation du skieur avant le départ.
    var showcase = false

    final class Rig {
        let camera = SCNNode(), sun = SCNNode()
        let ridgeSun = SCNNode(), ambient = SCNNode(), dome = SCNNode(), shower = SCNNode()
        let flakes = SCNParticleSystem()
        var appearance: SkiSky?
        var skier = SkiRider()
        var style = SkiStyle.alpine
        var showcase = false
        var flying = false
        let tracks = SkiTracks()
        var pose = SkiPose()
        var lastDistance: Double?
        var heading = MountainPoint(0,0,-1)
        var lastTime = 0.0
        // Angle de pente vu par la caméra, en radians, avec un léger retard.
        var incline: Float = 0
        var lean: Float = 0
        // Position latérale suivie par la caméra, avec un léger retard.
        var side = 0.0
        // Rapprochement de la caméra pendant une chute.
        var near: Float = 0
        var rival = SkiRider(ghost: true)
        var rivalPose = SkiPose()
    }

    func build(_ rig: Rig) -> SCNScene {
        let scene = SCNScene()
        let root = scene.rootNode
        let mountains = world.terrain.node(.white)
        mountains.geometry?.firstMaterial?.shaderModifiers = [.surface: SkiSky.snowShader]
        mountains.categoryBitMask = 2
        mountains.castsShadow = false
        root.addChildNode(mountains)
        rig.ridgeSun.light = SCNLight()
        rig.ridgeSun.light?.type = .directional
        rig.ridgeSun.light?.categoryBitMask = 2
        root.addChildNode(rig.ridgeSun)
        let kickers = world.ramps.node(UIColor(red: 0.9,green: 0.95,blue: 1,alpha: 1))
        kickers.geometry?.firstMaterial?.shaderModifiers = [.surface: SkiSky.groomShader]
        root.addChildNode(kickers)
        root.addChildNode(world.snow.node(UIColor(red: 0.94, green: 0.975, blue: 1, alpha: 1)))
        // Même matière et même lumière que le versant, pour un raccord invisible.
        let shoulder = world.shoulder.node(.white)
        shoulder.geometry?.firstMaterial?.shaderModifiers = [.surface: SkiSky.snowShader]
        shoulder.categoryBitMask = 2
        for node in [mountains,shoulder] {
            node.geometry?.firstMaterial?.setValue(SCNVector3(world.rock.x,world.rock.y,world.rock.z),forKey: "cliff")
        }
        shoulder.castsShadow = false
        root.addChildNode(shoulder)
        let forest = world.forest.node(UIColor(red: 0.05,green: 0.27,blue: 0.2,alpha: 1))
        forest.geometry?.firstMaterial?.shaderModifiers = [.surface: SkiSky.firShader]
        root.addChildNode(forest)
        SkiMarking.install(world,on: root)
        root.addChildNode(world.liftSteel.node(.darkGray))
        root.addChildNode(world.liftLight.node(UIColor(red: 0.66,green: 0.7,blue: 0.74,alpha: 1)))
        root.addChildNode(world.cabins.node(.systemRed))
        root.addChildNode(world.timber.node(UIColor(red: 0.39,green: 0.24,blue: 0.17,alpha: 1)))
        root.addChildNode(world.roofs.node(.white))
        root.addChildNode(world.windows.node(UIColor(red:0.98,green:0.73,blue:0.36,alpha:1)))
        root.addChildNode(world.eaves.node(UIColor(red:0.23,green:0.12,blue:0.095,alpha:1)))
        root.addChildNode(world.edge.node(UIColor(red: 0.79,green: 0.87,blue: 0.97,alpha: 1)))
        root.addChildNode(world.raceWhite.node(.white))
        root.addChildNode(world.finishDark.node(UIColor(red:0.03,green:0.07,blue:0.14,alpha:1)))
        root.addChildNode(world.red.node(UIColor(red:0.95,green:0.035,blue:0.14,alpha:1)))
        root.addChildNode(world.blue.node(.systemBlue))
        let sunlight = rig.sun
        sunlight.light = SCNLight()
        sunlight.light?.type = .directional
        sunlight.light?.categoryBitMask = 1 | 4
        sunlight.light?.shadowMapSize = CGSize(width: 1536,height: 1536)
        sunlight.light?.shadowRadius = 1.6
        sunlight.light?.shadowSampleCount = 8
        sunlight.light?.shadowBias = 1.4
        sunlight.light?.automaticallyAdjustsShadowProjection = false
        sunlight.light?.orthographicScale = 23
        sunlight.light?.zNear = 1
        sunlight.light?.zFar = 125
        root.addChildNode(sunlight)
        let ambient = rig.ambient
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        root.addChildNode(ambient)
        SkiSky.install(on:rig,root:root)
        sky.apply(to:scene,rig:rig)
        rig.camera.camera = SCNCamera()
        rig.camera.camera?.zNear = 0.5
        rig.camera.camera?.zFar = 30500
        rig.camera.camera?.fieldOfView = Self.lens
        rig.camera.camera?.wantsHDR = true
        rig.camera.camera?.wantsExposureAdaptation = false
        rig.camera.camera?.bloomIntensity = 0.3
        rig.camera.camera?.bloomThreshold = 1.05
        rig.camera.camera?.bloomBlurRadius = 9
        rig.camera.camera?.saturation = 1.18
        rig.camera.camera?.contrast = 0.04
        rig.camera.camera?.exposureOffset = 0.2
        rig.camera.camera?.vignettingIntensity = 0.18
        rig.camera.camera?.vignettingPower = 0.6
        mount(round.avatar,on: rig,root: root)
        root.addChildNode(rig.tracks.root)
        root.addChildNode(rig.camera)
        return scene
    }

    private func mount(_ style: SkiStyle, on rig: Rig, root: SCNNode) {
        rig.skier.root.removeFromParentNode()
        rig.rival.root.removeFromParentNode()
        rig.style = style
        rig.skier = SkiRider(style)
        rig.rival = SkiRider(style,ghost: true)
        rig.skier.root.enumerateHierarchy { node,_ in node.categoryBitMask = 4 }
        // Lumière réfléchie par la neige sur les volumes du skieur.
        let bounce = SCNNode()
        bounce.light = SCNLight()
        bounce.light?.type = .directional
        bounce.light?.categoryBitMask = 4
        bounce.light?.intensity = 360
        bounce.light?.color = UIColor(red:0.87,green:0.94,blue:1,alpha:1)
        bounce.simdOrientation = simd_quatf(from:MountainPoint(0,0,1),to:simd_normalize(MountainPoint(-0.76,0.38,0.52)))
        rig.skier.root.addChildNode(bounce)
        root.addChildNode(rig.skier.root)
        rig.rival.root.isHidden = true
        rig.rival.root.enumerateHierarchy { node,_ in node.categoryBitMask = 4 }
        root.addChildNode(rig.rival.root)
    }

    // Un grand-angle aplatit les pentes, comme une caméra d'action. Rester
    // proche d'un objectif normal pour que 40 % à l'écran ressemble à 40 %.
    private static let lens: CGFloat = 55

    private struct Placement {
        let position, normal, right: MountainPoint
        let orientation: simd_quatf
    }

    private func place(_ distance: Double, lane: Double, lateral: Double, speed: Double, facing: MountainPoint) -> Placement {
        let f = world.frame(distance)
        let local = world.frame(distance+0.9).lane(lane) - world.frame(distance-0.9).lane(lane)
        let right = simd_length_squared(f.right) > 0.01 ? simd_normalize(f.right) : MountainPoint(-facing.z,0,facing.x)
        let slope = simd_cross(right,local)
        let normal = slope.y > 0.01 ? simd_normalize(slope) : MountainPoint(0,1,0)
        let forward = simd_normalize(simd_cross(normal,right))
        let yaw = Float(atan2(9*lateral,max(6,speed)))
        let basis = simd_quatf(simd_float3x3(columns: (right,normal,-forward)))
        return Placement(position: f.lane(lane)+normal*SkiPose.clearance,normal: normal,right: right,
                         orientation: basis*simd_quatf(angle: -yaw,axis: [0,1,0]))
    }

    private func facing(_ distance: Double) -> MountainPoint {
        let axis = world.frame(distance+5).center-world.frame(distance-4).center
        return simd_length(axis) > 0.1 ? simd_normalize(axis) : MountainPoint(0,0,-1)
    }

    func update(_ rig: Rig, _ scene: SCNScene) {
        if rig.appearance != sky { sky.apply(to:scene,rig:rig) }
        let changed = rig.style != round.avatar
        if changed { mount(round.avatar,on: rig,root: scene.rootNode) }
        let f = world.frame(round.distance)
        let facing = facing(round.distance)
        let delta = round.distance - (rig.lastDistance ?? round.distance)
        let reset = changed || rig.lastDistance == nil || delta < 0 || delta > 8
        let dt: Float = reset ? 0.12 : Float(max(0,round.elapsed-rig.lastTime))
        rig.lastDistance = round.distance
        rig.lastTime = round.elapsed
        if reset { rig.pose = SkiPose(); rig.heading = facing; rig.rivalPose = SkiPose() }
        rig.pose.style = round.avatar
        rig.rivalPose.style = round.avatar
        // Extension quand la neige se dérobe, flexion dans les creux.
        // En vol, ramener les genoux, puis tendre les jambes avant de toucher.
        let terrain = round.fall != nil ? 0.3 : round.airborne ? Float(round.rise > -2.5 ? 0.45 : -0.1) : Float(round.load-1/hypot(1,round.grade))*0.5+Float((round.swell.rise-0.15)*1.1)*(world.moguls == nil ? 0 : 1)
        rig.pose.update(dt: dt,speed: Float(round.glide),steering: Float(round.steer*0.56),
                        lateral: Float(round.lateralSpeed),bend: Float(round.sway),terrain: terrain,
                        distance: Float(round.distance),tuck: Float(round.tuck))
        let heading = rig.heading + (facing-rig.heading)*(1-exp(-10*dt))
        rig.heading = simd_length(heading) > 0.1 ? simd_normalize(heading) : facing
        let spot = place(round.distance,lane: round.lane,lateral: round.lateralSpeed,speed: round.glide,facing: facing)
        let normal = spot.normal, right = spot.right
        // Bosse sous un skieur tombé.
        let bed = MountainPoint(0,Float(round.swell.rise),0)
        SCNTransaction.begin()
        // Du portrait de départ à la poursuite, en un seul mouvement.
        let sweep = rig.showcase && !showcase
        rig.showcase = showcase
        if sweep { SCNTransaction.animationDuration = 1.3 } else { SCNTransaction.disableActions = true }
        // Les crêtes conservent leur propre lumière même si le joueur
        // entre dans l’ombre portée d’un autre versant.
        let visibility = world.sunlight(at:round.distance,evening:sky == .evening)
        rig.sun.light?.intensity = (rig.ridgeSun.light?.intensity ?? 0)*visibility
        let rider = rig.skier.root
        // En poudreuse, les skis disparaissent sous la surface.
        let sunk: Float = world.powder && !round.airborne ? 0.13 : 0
        rider.simdPosition = spot.position+MountainPoint(0,Float(round.lift),0)-normal*sunk
        rider.simdOrientation = spot.orientation*simd_quatf(angle: Float(round.attitude),axis: [1,0,0])
        if round.skid > 0.02 {
            // Skis en travers de la trajectoire : le dérapage se voit.
            rider.simdOrientation = rider.simdOrientation*simd_quatf(angle: -Float(copysign(round.skid*0.55,round.heading)),axis: [0,1,0])
        }
        if round.spin != 0 || round.flip != 0 {
            // Tourner autour du bassin, pas autour des skis.
            let waist = MountainPoint(0,0.72,0), from = rider.simdOrientation.act(waist)
            rider.simdOrientation = rider.simdOrientation*simd_quatf(angle: -Float(round.spin),axis: [0,1,0])*simd_quatf(angle: Float(round.flip),axis: [1,0,0])
            rider.simdPosition += from-rider.simdOrientation.act(waist)
        }
        var tumble: SkiRider.Tumble?
        if let fall = round.fall {
            // Une roulade, une glissade sur le flanc, puis on se relève.
            var ground = simd_float4x4(spot.orientation)
            ground.columns.3 = MountainPoint4(spot.position+bed-normal*SkiPose.clearance,1)
            let down = SkiRider.Tumble(progress: Float(fall.progress),side: Float(fall.side),speed: Float(round.glide),ground: ground)
            tumble = down
            let t = down.progress, lying = down.lying, side = down.side
            let roll = simd_quatf(angle: -side*1.5*lying,axis: [0,0,1])*simd_quatf(angle: -2*Float.pi*SkiRider.Tumble.ease(t,0.02,0.5),axis: [1,0,0])
            let spin = simd_quatf(angle: side*(1.1*lying+0.25*sin(t*14)*lying*(1-t)),axis: [0,1,0])
            let waist = MountainPoint(0,0.72,0)
            // Deux rebonds amortis, puis le corps s'enfonce un peu dans la neige.
            let hop = 0.55*sin(Float.pi*min(1,t/0.3))+(t > 0.3 ? 0.16*sin(Float.pi*min(1,(t-0.3)/0.16)) : 0)
            rider.simdOrientation = spot.orientation*spin*roll
            rider.simdPosition = spot.position+bed+normal*(0.72-0.51*lying+hop)-rider.simdOrientation.act(waist)
        }
        if rig.flying != round.airborne { rig.flying = round.airborne; rig.skier.settle() }
        // À la réception, les deux skis soulèvent une gerbe.
        rig.skier.apply(rig.pose,moving: round.playing && !round.airborne,brake: Float(max(round.brake,round.skid*1.2,round.impact*1.3)),speed: Float(round.glide),travel: Float(round.distance),tumble: tumble,deep: world.powder)
        if reset { rig.tracks.clear() }
        rig.tracks.shade(Float(visibility),evening: sky == .evening)
        if round.airborne { rig.tracks.lift() }
        else if let tumble, delta > 0 && !reset {
            // Le corps laisse un sillon large et irrégulier, interrompu par les rebonds.
            if tumble.lying > 0.5, tumble.progress > 0.24 { rig.tracks.slide(center: spot.position+bed+normal*(0.014-SkiPose.clearance),across: right) }
            else { rig.tracks.lift() }
        }
        else if delta > 0 && !reset {
            rig.tracks.add(center: rider.simdPosition+normal*(0.014+sunk-SkiPose.clearance),across: rider.simdOrientation.act([1,0,0]),
                           spread: round.avatar == .snowboard ? 0.1 : round.avatar == .monoski ? 0.13 :
                            0.154 + rig.pose.compression*0.056,
                           edge: abs(rig.pose.turn)*0.09+Float(max(round.brake,round.skid*1.5))*0.16+(world.powder ? 0.11 : 0))
        }
        // Le fantôme s'efface au contact pour ne jamais masquer la ligne.
        if let rival = ghost?.sample(at: round.elapsed), round.distance > 0 || round.playing {
            let speed = max(5,round.glide)
            rig.rivalPose.update(dt: dt,speed: Float(speed),steering: Float(rival.lateral)*0.3,lateral: Float(rival.lateral),
                                 bend: 0,terrain: 0,distance: Float(rival.distance))
            let there = place(rival.distance,lane: rival.lane,lateral: rival.lateral,speed: speed,
                              facing: self.facing(rival.distance))
            rig.rival.root.simdPosition = there.position+MountainPoint(0,Float(rival.lift),0)
            rig.rival.root.simdOrientation = there.orientation
            rig.rival.apply(rig.rivalPose,moving: false,brake: 0,speed: 0)
            let gap = simd_distance(there.position,spot.position)
            let behind = rival.distance < round.distance-1.5
            rig.rival.root.opacity = behind ? 0 : CGFloat(min(0.42,max(0.06,(gap-0.8)*0.2)))
            rig.rival.root.isHidden = behind
        } else { rig.rival.root.isHidden = true }
        // Stabiliser le volume d’ombre sur la grille des texels de la lumière.
        let rotation = rig.sun.simdOrientation
        let center = rotation.inverse.act(f.center+rig.heading*8)
        let texel: Float = 46/1536
        let snapped = MountainPoint((center.x/texel).rounded()*texel,(center.y/texel).rounded()*texel,center.z+65)
        rig.sun.simdPosition = rotation.act(snapped)
        // La caméra ne suit qu'une partie de la pente, et avec retard. L'écart
        // entre l'horizon et la piste reste donc l'angle réel, et la neige se
        // dérobe sous les skis au passage d'une rupture.
        let ahead = world.frame(round.distance+15).center-world.frame(round.distance-3).center
        let incline = atan2(-ahead.y,max(0.1,hypot(ahead.x,ahead.z)))
        rig.incline = reset ? incline : rig.incline+(incline-rig.incline)*(1-exp(-3.2*dt))
        rig.lean += (rig.pose.turn*0.045-rig.lean)*(1-exp(-5*dt))
        let viewPitch = 0.07 + max(-0.2,min(0.75,rig.incline))*0.62
        rig.camera.camera?.fieldOfView = Self.lens + min(9,max(0,round.glide-8)*0.5)
        let flat = simd_normalize(MountainPoint(rig.heading.x,0,rig.heading.z))
        // Passer devant la porte enfourchée pour que son fanion ne cache pas la chute.
        rig.near = reset ? 0 : rig.near+((tumble.map { $0.progress < 0.8 } == true ? 1 : 0)-rig.near)*(1-exp(-3.5*dt))
        let back = 8.1-3.7*rig.near
        // Laisser le skieur se décaler à l'écran avant de le rejoindre : le
        // virage se voit dès la première image.
        rig.side = reset ? round.lane : rig.side+(round.lane-rig.side)*Double(1-exp(-4.5*dt))
        var eye = f.lane(rig.side*0.88)-rig.heading*back+MountainPoint(0,2.25,0)
        eye.y = max(eye.y,world.frame(round.distance-Double(back)).lane(rig.side*0.88).y+1.3)
        // Suivre une partie du vol : le skieur monte dans l’image et son ombre reste au sol.
        eye.y += Float(round.hover)*0.5
        var focus = eye+flat*10-MountainPoint(0,10*tan(viewPitch+0.16*rig.near),0)-right*Float(rig.side*1.1)
        var up = simd_normalize(MountainPoint(0,1,0)+right*rig.lean)
        if showcase {
            // Plan rapproché, skieur dans la moitié haute au-dessus des réglages.
            let chest = rider.simdPosition+MountainPoint(0,0.9,0)
            eye = chest+rig.heading*3.6+right*3.6+MountainPoint(0,0.7,0)
            focus = chest-MountainPoint(0,0.72,0)
            up = [0,1,0]
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "previewSide") && UserDefaults.standard.bool(forKey: "demo") {
            let wide = UserDefaults.standard.bool(forKey: "previewGrade")
            eye = rider.simdPosition-rig.heading*0.68-right*(wide ? 8.3 : 3.15)+MountainPoint(0,wide ? 2 : 1.05,0)
            focus = rider.simdPosition+MountainPoint(0,0.93,0)
            up = [0,1,0]
        }
        // Panorama seul, pour comparer au vrai paysage : cap en degrés depuis le nord.
        if let look = UserDefaults.standard.string(forKey: "previewLook").flatMap(Float.init) {
            let angle = look * .pi/180
            eye = f.center+MountainPoint(0,45,0)
            focus = eye+MountainPoint(sin(angle),0.06,-cos(angle))*10
            up = [0,1,0]
        }
        #endif
        rig.dome.simdPosition = eye
        rig.shower.simdPosition = f.center+flat*11+MountainPoint(0,3,0)
        rig.camera.simdPosition = eye
        rig.camera.simdLook(at: focus,up: up,localFront: [0,0,-1])
        SCNTransaction.commit()
    }
}

private func MountainPoint4(_ p: MountainPoint, _ w: Float) -> SIMD4<Float> { [p.x,p.y,p.z,w] }

/// Sillons des skis : fond tassé, flancs à l'ombre et bourrelets clairs. Ils
/// s'élargissent avec la prise de carre, au freinage et pendant une glissade.
final class SkiTracks {
    let root = SCNNode()
    private struct Cut { let left, right, across: MountainPoint; let width, depth: Float; let joined, body: Bool }
    private var cuts = [Cut]()
    private var joined = false
    private var bodily = false
    private var light: CGFloat = -1
    private let material = SCNMaterial()
    private static let limit = 130
    // Profil en travers : position, hauteur, couleur et opacité.
    private static let profile: [(x: Float, lip: Float, y: Float, tint: SIMD3<Float>, alpha: Float)] = [
        (-1,-1.1,0,[1,1,1],0),(-1,-0.5,0.014,[1,1,1],0.34),(-1,0,0.004,[0.15,0.27,0.55],0.62),
        (-0.4,0,0,[0.3,0.45,0.74],0.4),(0.4,0,0,[0.34,0.5,0.78],0.34),
        (1,0,0.004,[0.2,0.33,0.62],0.46),(1,0.5,0.014,[1,1,1],0.34),(1,1.1,0,[1,1,1],0)]

    init() {
        material.lightingModel = .constant
        material.diffuse.contents = UIColor.white
        material.isDoubleSided = true
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        root.castsShadow = false
    }

    func clear() {
        cuts.removeAll()
        joined = false
        root.geometry = nil
    }

    /// Interrompre les sillons pendant un saut.
    func lift() { joined = false }

    /// Les bourrelets suivent la lumière du versant.
    func shade(_ visibility: Float, evening: Bool) {
        let level = CGFloat((evening ? 0.5 : 0.62)+(evening ? 0.24 : 0.36)*max(0,min(1,visibility)))
        guard abs(level-light) > 0.01 else { return }
        light = level
        material.multiply.contents = UIColor(red: level,green: level,blue: min(1,level*1.04),alpha: 1)
    }

    func slide(center: MountainPoint, across: MountainPoint) {
        if !bodily { joined = false }
        let n = Float(cuts.count), rough = sin(n*2.3)*0.5+sin(n*0.9+1)*0.5
        append(Cut(left: center+across*rough*0.07,right: center,across: across,width: 0.36+0.09*rough,depth: 2.6,joined: joined,body: true))
    }

    func add(center: MountainPoint, across: MountainPoint, spread: Float, edge: Float) {
        if bodily { joined = false }
        append(Cut(left: center-across*spread,right: center+across*spread,across: across,width: 0.034+edge,
                   depth: 1+edge*6,joined: joined,body: false))
    }

    private func append(_ cut: Cut) {
        let center = (cut.left+cut.right)/2
        if joined, let last = cuts.last, simd_distance((last.left+last.right)/2,center) < 0.3 { return }
        cuts.append(cut)
        joined = true
        bodily = cut.body
        if cuts.count > Self.limit { cuts.removeFirst(cuts.count-Self.limit) }
        guard cuts.count > 1 else { return }
        let profile = Self.profile, n = Int32(profile.count)
        var points = [SCNVector3](), colors = [SIMD4<Float>](), indices = [Int32]()
        points.reserveCapacity(cuts.count*profile.count*2)
        for side in 0...1 {
            for (i,cut) in cuts.enumerated() {
                let p = side == 0 ? cut.left : cut.right
                // Le sillon du corps naît et meurt en douceur, avec un fond inégal.
                let end = i+1 < cuts.count && !cuts[i+1].joined && cut.body
                let grain = 0.5+0.22*sin(Float(i)*1.7)
                let fade = min(1,Float(i)/30)*(!cut.body ? 1 : !cut.joined || end ? 0 : grain)
                for k in profile {
                    let x = k.x*cut.width+k.lip*0.032*cut.depth
                    points.append(SCNVector3(p+cut.across*x+MountainPoint(0,k.y*cut.depth,0)))
                    colors.append(SIMD4(k.tint,k.alpha*fade))
                }
                guard i > 0, cut.joined, !(cut.body && side == 1) else { continue }
                let b = Int32(points.count)-n, a = b-n
                for k in 0..<n-1 { indices += [a+k,a+k+1,b+k,a+k+1,b+k+1,b+k] }
            }
        }
        guard !indices.isEmpty else { root.geometry = nil; return }
        let tint = SCNGeometrySource(data: colors.withUnsafeBytes { Data($0) },semantic: .color,vectorCount: colors.count,
                                     usesFloatComponents: true,componentsPerVector: 4,bytesPerComponent: 4,
                                     dataOffset: 0,dataStride: MemoryLayout<SIMD4<Float>>.stride)
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points),tint],
                                   elements: [SCNGeometryElement(indices: indices,primitiveType: .triangles)])
        geometry.materials = [material]
        root.geometry = geometry
    }
}
