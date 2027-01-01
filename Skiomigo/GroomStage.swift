import SceneKit
import UIKit

/// Décor autour de la dameuse, reconstruit en arrière-plan quand elle avance.
struct GroomSector: @unchecked Sendable {
    /// Demi-côté de la grille moyenne, avant le panorama.
    static let reach: Float = 700
    let center: SIMD2<Float>
    let world: SkiWorld
    /// Arbres, pylônes et bâtiments : position et rayon.
    let obstacles: [SIMD3<Float>]
}

extension SkiWorld {
    /// Hasard stable d'une maille : les sapins ne bougent pas d'un secteur à l'autre.
    private static func chance(_ x: Int, _ z: Int, _ salt: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: x&*73856093 ^ z&*19349663 ^ salt&*83492791)
        h = (h ^ (h >> 13))&*1274126177
        return Float((h ^ (h >> 16)) & 65535)/65536
    }

    /// Secteur du mode dameuse : aucun tracé de course, toutes les pistes à leur place.
    init?(around center: SIMD2<Float>, ground: GroomGround, base: Float, lifts: [Piste], facts: [String: LiftFacts], obstacles: inout [SIMD3<Float>]) {
        let plan = ground.plan, dem = ground.dem, reach = GroomSector.reach
        marking = ("",.other); markerCount = 0
        powder = ground.scene == .powder
        rock = Self.rock(plan.latitude,plan.longitude)
        length = 1
        frames = [Frame(center: [center.x,0,center.y],right: [1,0,0]),Frame(center: [center.x,0,center.y-1],right: [1,0,0])]
        func smooth(_ a: Float,_ b: Float,_ x: Float) -> Float { GroomGround.smooth(a,b,x) }
        let middle: Float = ground.scene == .powder ? 0.5 : 0.38
        func rise(_ p: SIMD2<Float>) -> Float { ground.bench(p,plan.nearest(p))-base+middle }

        // Lumière du versant, vers les deux heures du jeu.
        let eye = MountainPoint(center.x,rise(center),center.y)
        func visibility(_ sun: MountainPoint) -> Float {
            SkiSun.visibility(toward: sun) { dx,dz in
                dem.height(Double(eye.x)+dx,Double(eye.z)+dz).map { $0-Double(base)-Double(eye.y) }
            }
        }
        let light = SIMD2(visibility(SkiSun.morning),visibility(SkiSun.evening))
        exposure = [light,light]

        // Grille de 10 m, calée sur le monde pour que les secteurs se superposent.
        let step: Float = 10, n = Int(reach/step)
        let i0 = Int((center.x/step).rounded())-n, j0 = Int((center.y/step).rounded())-n, count = 2*n+1
        let lowland = Float(min(900,Double(eye.y+base)-500)*max(0,min(1,(58-plan.latitude)/8)))-base
        var soil = [MountainPoint: SIMD4<Float>](), rows = [[MountainPoint]]()
        for j in 0..<count {
            if Task.isCancelled { return nil }
            var row = [MountainPoint]()
            for i in 0..<count {
                let at = SIMD2(Float(i0+i),Float(j0+j))*step, near = plan.nearest(at)
                let p = MountainPoint(at.x,ground.bench(at,near)-base+middle,at.y)
                var land = dem.land(Double(at.x),Double(at.y)) ?? .zero
                if dem.surveyed(Double(at.x),Double(at.y)) { land[0] = dem.forest(Double(at.x),Double(at.y)) ? 1 : 0 }
                if let near { let half = plan.runs[near.run].half; land *= smooth(half+2,half+18,near.distance) }
                soil[p] = land
                row.append(p)
            }
            if let last = rows.last { for i in 1..<count { terrain.quad(last[i-1],row[i-1],row[i],last[i]) } }
            rows.append(row)
        }
        let low = SIMD2(Float(i0),Float(j0))*step, high = low+Float(count-1)*step
        panorama(dem,base: Double(base),low: low,high: high,soil: &soil,sectors: 720)
        if Task.isCancelled { return nil }
        terrain.soften()
        for q in terrain.positions {
            let land = soil[MountainPoint(q)] ?? .zero
            terrain.ground.append([land[0],1-smooth(lowland-350,lowland,q.y),land[1],1])
            terrain.uv.append(CGPoint(x: CGFloat(land[2]),y: CGFloat(land[3])))
        }

        // Vrais sapins, serrés près de l'engin et clairsemés plus loin.
        for (cell,inside,outside) in [(Float(11),Float(0),Float(390)),(26,390,690)] {
            let k0 = Int(((center.x-outside)/cell).rounded()), k1 = Int(((center.x+outside)/cell).rounded())
            let l0 = Int(((center.y-outside)/cell).rounded()), l1 = Int(((center.y+outside)/cell).rounded())
            for k in k0...k1 { for l in l0...l1 {
                let at = (SIMD2(Float(k),Float(l))+SIMD2(Self.chance(k,l,1),Self.chance(k,l,2))*0.8)*cell
                let away = max(abs(at.x-center.x),abs(at.y-center.y))
                guard away >= inside, away < outside else { continue }
                let wood = dem.surveyed(Double(at.x),Double(at.y)) ? dem.forest(Double(at.x),Double(at.y)) :
                    (dem.land(Double(at.x),Double(at.y))?[0] ?? 0) > 0.5
                guard wood else { continue }
                if let near = plan.nearest(at), near.distance < plan.runs[near.run].half+3.5 { continue }
                let y = rise(at)
                let height = (6+Self.chance(k,l,3)*11)*(0.35+0.65*min(1,max(0,(2150-y-base)/350)))
                let root = MountainPoint(at.x,y-0.8,at.y), turn = Self.chance(k,l,4)*6
                let sides = inside == 0 ? 6 : 5
                if inside == 0 {
                    timber.beam(root,root+[0,height*0.3,0],height*0.018)
                    obstacles.append([at.x,at.y,0.5])
                }
                forest.tier(root+[0,height*0.12,0],height: height*0.7,radius: height*0.22,turn: turn,sides: sides)
                forest.tier(root+[0,height*0.42,0],height: height*0.6,radius: height*0.155,turn: turn+1,sides: sides)
                snow.tier(root+[0,height*0.45,0],height: height*0.36,radius: height*0.145,turn: turn,sides: sides)
                snow.tier(root+[0,height*0.73,0],height: height*0.31,radius: height*0.084,turn: turn+1,sides: sides)
            } }
        }
        if Task.isCancelled { return nil }

        // Remontées à leur vraie place. Leurs pylônes se contournent.
        let lines = lifts.map { lift in
            (name: lift.n,kind: LiftKind(lift.t),look: LiftLook(facts[lift.liftKey],kind: LiftKind(lift.t),length: Double(lift.mapLength)),path: lift.coordinates.map {
                MountainPoint(Float(($0.longitude-plan.longitude)*plan.scale),0,Float((plan.latitude-$0.latitude)*110540))
            })
        }
        let soilHeight = Ground(height: { x,z in dem.height(Double(x),Double(z)) == nil ? nil : rise([x,z]) },axis: { _,_ in nil })
        let starts = install(lines,ground: soilHeight,low: [low.x,0,low.y],high: [high.x,0,high.y])
        obstacles += pylons.map { [$0.x,$0.z,0.7] }

        let gares = starts.map { SIMD2($0.x,$0.z) }
        obstacles += gares.map { [$0.x,$0.y,4] }
        for b in dem.buildings([Double(low.x),Double(low.y)],[Double(high.x),Double(high.y)]).prefix(900) {
            let at = SIMD2(b.east,b.south), size = max(b.length,b.width)/2
            if gares.contains(where: { simd_distance($0,at) < 16 }) { continue }
            if let near = plan.nearest(at), near.distance < plan.runs[near.run].half+min(8,size) { continue }
            chalet([at.x,rise(at),at.y],[b.length,b.width,b.turn],b.height > 0 ? b.height : min(8,4+b.width*0.25))
            obstacles.append([at.x,at.y,size*0.8])
        }

        // Jalons tous les 40 m, à la couleur de la piste.
        for (r,run) in plan.runs.enumerated() {
            guard run.line.contains(where: { max(abs($0.x-center.x),abs($0.y-center.y)) < reach+400 }) else { continue }
            let color: WritableKeyPath<SkiWorld,Mesh> = switch run.difficulty {
            case .novice: \.markers; case .easy: \.blue; case .intermediate: \.red; case .advanced: \.finishDark; case .other: \.orange }
            for d in stride(from: Float(8),to: run.length,by: 40) {
                let (c,way) = run.at(d)
                guard max(abs(c.x-center.x),abs(c.y-center.y)) < 600 else { continue }
                for side: Float in [-1,1] {
                    let at = c+SIMD2(-way.y,way.x)*side*(run.half+1.2)
                    // Pas de jalon au milieu de la piste voisine.
                    if let near = plan.nearest(at), near.distance < plan.runs[near.run].half+0.4 || near.run != r && near.distance < 8 { continue }
                    let foot = MountainPoint(at.x,rise(at)-0.5,at.y)
                    self[keyPath: color].beam(foot,foot+[0,2.1,0],0.045)
                    raceWhite.beam(foot+[0,2.1,0],foot+[0,2.3,0],0.05)
                }
            }
        }
    }
}

/// Calculs lourds, hors du fil principal : secteurs du décor.
actor GroomScout {
    private let ground: GroomGround, base: Float, lifts: [Piste]
    init(_ plan: GroomPlan, _ scene: GroomScene, base: Float, lifts: [Piste]) {
        ground = GroomGround(plan,scene); self.base = base; self.lifts = lifts
    }
    func sector(_ center: SIMD2<Float>) async -> GroomSector? {
        let facts = (try? await LiftFacts.load()) ?? [:]
        var obstacles = [SIMD3<Float>]()
        guard let world = SkiWorld(around: center,ground: ground,base: base,lifts: lifts,facts: facts,obstacles: &obstacles) else { return nil }
        return GroomSector(center: center,world: world,obstacles: obstacles)
    }
}

/// Neige au mètre près autour de l'engin, et rubans de velours.
actor GroomPaver {
    private struct Patch { let floor, raw: [Float] }
    private struct Made: @unchecked Sendable { let geometry: SCNGeometry }
    private let ground: GroomGround, base: Float
    private var patches = [SIMD2<Int32>: Patch]()
    private static let edge = GroomField.side+3, side = GroomField.side

    init(_ plan: GroomPlan, _ scene: GroomScene, base: Float) { ground = GroomGround(plan,scene); self.base = base }

    private func patch(_ key: SIMD2<Int32>) -> Patch {
        if let known = patches[key] { return known }
        var floor = [Float](), raw = [Float]()
        for z in -1...Self.side+1 { for x in -1...Self.side+1 {
            let p = SIMD2(Float(Int(key.x)*Self.side+x),Float(Int(key.y)*Self.side+z)), near = ground.plan.nearest(p)
            floor.append(ground.bench(p,near)-base); raw.append(ground.raw(p,near))
        } }
        if patches.count > 240 { patches.removeAll() }
        let made = Patch(floor: floor,raw: raw)
        patches[key] = made
        return made
    }

    /// Carreau de 32 m. Coordonnées locales au coin nord-ouest.
    func tile(_ key: SIMD2<Int32>, _ field: GroomField) -> Tile {
        let patch = patch(key), e = Self.edge, n = Self.side+1
        var done = [Float](repeating: 0,count: e*e), y = patch.floor
        for z in 0..<e { for x in 0..<e {
            let k = z*e+x
            done[k] = field[Int(key.x)*Self.side+x-1,Int(key.y)*Self.side+z-1]
            y[k] += patch.raw[k]*(1-done[k])+GroomGround.packed*done[k]
        } }
        var points = [SIMD3<Float>](), normals = points, tints = [SIMD4<Float>](), indices = [UInt16]()
        for z in 0..<n { for x in 0..<n {
            let k = (z+1)*e+x+1
            points.append([Float(x),y[k],Float(z)])
            normals.append(simd_normalize([y[k-1]-y[k+1],2,y[k-e]-y[k+e]]))
            // Creux et bosses : la neige tassée des creux est plus bleue.
            let mean = (y[k-2 < 0 ? k : k-1]+y[k+1]+y[k-e]+y[k+e])/4
            tints.append([done[k],max(0,min(1,0.5+(patch.raw[k]-0.32)*1.1)),max(0,min(1,0.5+(y[k]-mean)*4)),1])
        } }
        for z in 0..<n-1 { for x in 0..<n-1 {
            let a = UInt16(z*n+x), b = a+1, c = a+UInt16(n), d = c+1
            indices += [a,c,b,b,c,d]
        } }
        // Jupe : ferme le raccord avec la grille moyenne.
        func skirt(_ list: [Int]) {
            for k in list { points.append(points[k]-[0,1.6,0]); normals.append(normals[k]); tints.append(tints[k]) }
            let first = points.count-list.count
            for i in 1..<list.count {
                let a = UInt16(list[i-1]), b = UInt16(list[i]), c = UInt16(first+i-1), d = UInt16(first+i)
                indices += [a,b,c,b,d,c]
            }
        }
        skirt((0..<n).map { $0 }); skirt((0..<n).map { (n-1)*n+$0 })
        skirt((0..<n).map { $0*n }); skirt((0..<n).map { $0*n+n-1 })
        return Tile(key: key,geometry: Self.geometry(points,normals,tints,nil,indices))
    }
    struct Tile: @unchecked Sendable { let key: SIMD2<Int32>, geometry: SCNGeometry }

    /// Passage de la fraise, posé juste au-dessus de la neige damée.
    func ribbon(_ marks: [GroomShift.Mark], from start: Int) -> Ribbon? {
        var points = [SIMD3<Float>](), normals = points, uv = [SIMD2<Float>](), indices = [UInt16]()
        let across: [Float] = [-2.8,-1.4,0,1.4,2.8]
        var lane = 0
        for (i,m) in marks.enumerated() {
            if !m.joined { lane += 1 }
            let right = SIMD2(cos(m.heading),sin(m.heading))
            let row = across.map { s -> SIMD3<Float> in
                let p = SIMD2(m.x,m.z)+right*s, near = ground.plan.nearest(p)
                // Deux passages qui se chevauchent n'ont jamais la même hauteur.
                return [p.x,ground.bench(p,near)-base+GroomGround.packed+0.03+Float((start/60+lane)%5)*0.007,p.y]
            }
            let first = points.count
            let slope = simd_normalize(simd_cross(row[4]-row[0],[-right.y*1,0,right.x]))
            points += row
            normals += [SIMD3<Float>](repeating: slope.y < 0 ? -slope : slope,count: 5)
            uv += across.map { [$0/4,Float(start+i)*GroomShift.mark/4] }
            guard i > 0, m.joined, m.quality >= 0.6 else { continue }
            for k in 0..<4 {
                let a = UInt16(first-5+k), b = a+1, c = UInt16(first+k), d = c+1
                indices += [a,b,c,b,d,c]
            }
        }
        guard !indices.isEmpty else { return nil }
        // Pente réelle du ruban, pour la lumière.
        var sums = [SIMD3<Float>](repeating: .zero,count: points.count)
        for t in stride(from: 0,to: indices.count,by: 3) {
            let (a,b,c) = (Int(indices[t]),Int(indices[t+1]),Int(indices[t+2]))
            var face = simd_cross(points[b]-points[a],points[c]-points[a])
            if face.y < 0 { face = -face }
            sums[a] += face; sums[b] += face; sums[c] += face
        }
        for i in normals.indices where simd_length_squared(sums[i]) > 0.0001 { normals[i] = simd_normalize(sums[i]) }
        return Ribbon(geometry: Self.geometry(points,normals,nil,uv,indices),center: [marks[marks.count/2].x,marks[marks.count/2].z])
    }
    struct Ribbon: @unchecked Sendable { let geometry: SCNGeometry, center: SIMD2<Float> }

    private static func geometry(_ points: [SIMD3<Float>],_ normals: [SIMD3<Float>],_ tints: [SIMD4<Float>]?,_ uv: [SIMD2<Float>]?,_ indices: [UInt16]) -> SCNGeometry {
        func source<T>(_ list: [T],_ semantic: SCNGeometrySource.Semantic,_ parts: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: list.withUnsafeBytes { Data($0) },semantic: semantic,vectorCount: list.count,usesFloatComponents: true,
                              componentsPerVector: parts,bytesPerComponent: 4,dataOffset: 0,dataStride: MemoryLayout<T>.stride)
        }
        var sources = [source(points,.vertex,3),source(normals,.normal,3)]
        if let tints { sources.append(source(tints,.color,4)) }
        if let uv { sources.append(source(uv,.texcoord,2)) }
        return SCNGeometry(sources: sources,elements: [SCNGeometryElement(indices: indices,primitiveType: .triangles)])
    }
}

/// Dameuse dessinée : chenilles, cabine, lame et fraise. Aucune marque.
@MainActor final class GroomModel {
    let root = SCNNode()
    private let blade = SCNNode(), tail = SCNNode(), roll = SCNNode(), lamp = SCNNode()
    private let belt = SCNMaterial(), plume = SCNParticleSystem(), exhaust = SCNParticleSystem()
    private var travel: Float = 0, drop: Float = 1

    private static func paint(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat,shine: CGFloat = 0.25) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .blinn
        m.diffuse.contents = UIColor(red: r,green: g,blue: b,alpha: 1)
        m.specular.contents = UIColor(white: shine,alpha: 1)
        m.shininess = 0.6
        return m
    }
    private let red = paint(0.86,0.07,0.06,shine: 0.5), dark = paint(0.06,0.07,0.09), steel = paint(0.55,0.58,0.62,shine: 0.6)
    private let glass = paint(0.07,0.14,0.2,shine: 1), black = paint(0.025,0.025,0.03)

    @discardableResult private func box(_ size: SIMD3<Float>,_ at: SIMD3<Float>,_ material: SCNMaterial,round: CGFloat = 0.04,on parent: SCNNode? = nil) -> SCNNode {
        let shape = SCNBox(width: CGFloat(size.x),height: CGFloat(size.y),length: CGFloat(size.z),chamferRadius: round)
        shape.chamferSegmentCount = 2
        shape.materials = [material]
        let node = SCNNode(geometry: shape)
        node.simdPosition = at
        (parent ?? root).addChildNode(node)
        return node
    }
    @discardableResult private func tube(_ a: SIMD3<Float>,_ b: SIMD3<Float>,_ radius: CGFloat,_ material: SCNMaterial,on parent: SCNNode? = nil) -> SCNNode {
        let shape = SCNCylinder(radius: radius,height: CGFloat(simd_distance(a,b)))
        shape.radialSegmentCount = 14
        shape.materials = [material]
        let node = SCNNode(geometry: shape)
        node.simdPosition = (a+b)/2
        node.simdOrientation = simd_quatf(from: [0,1,0],to: simd_normalize(b-a))
        (parent ?? root).addChildNode(node)
        return node
    }
    /// Profil extrudé en travers de l'engin. Points (avant, haut).
    private func slab(_ outline: [(Float,Float)],width: Float,at x: Float,_ material: SCNMaterial,round: CGFloat = 0.05) {
        let path = UIBezierPath()
        for (i,p) in outline.enumerated() {
            let q = CGPoint(x: CGFloat(p.0),y: CGFloat(p.1))
            i == 0 ? path.move(to: q) : path.addLine(to: q)
        }
        path.close()
        let shape = SCNShape(path: path,extrusionDepth: CGFloat(width))
        shape.chamferRadius = round
        shape.materials = [material]
        let node = SCNNode(geometry: shape)
        // Le profil regarde vers l'avant, qui est -Z.
        node.simdOrientation = simd_quatf(angle: .pi/2,axis: [0,1,0])
        node.simdPosition = [x,0,0]
        root.addChildNode(node)
    }

    init() {
        tracks()
        // Châssis, moteur et plateau.
        box([2.1,0.55,5.2],[0,0.95,0.1],dark)
        slab([(2.55,1.2),(2.35,1.85),(1.2,2.0),(-0.2,1.95),(-0.2,1.2)],width: 2.5,at: 0,red)
        box([2.7,0.16,2.9],[0,1.3,1.75],dark)
        box([2.3,0.75,1.5],[0,1.72,1.35],red,round: 0.12)
        for x: Float in [-0.7,0,0.7] { box([0.5,0.5,0.05],[x,1.75,2.13],black,round: 0.01) }
        // Cabine avancée, vitres sur tout le tour.
        slab([(1.95,1.9),(1.45,3.25),(-0.25,3.3),(-0.55,2.6),(-0.5,1.9)],width: 2.25,at: 0,glass,round: 0.1)
        box([2.34,0.14,1.9],[0,3.33,-0.58],red,round: 0.06)
        for x: Float in [-1.13,1.13] {
            tube([x,1.9,-1.98],[x,3.28,-1.46],0.055,red); tube([x,1.9,0.5],[x,3.3,0.24],0.065,red); tube([x,1.9,-0.62],[x,3.3,-0.62],0.04,red)
            // Rétroviseurs.
            tube([x,2.9,-1.55],[x*1.4,2.95,-1.75],0.025,black); box([0.24,0.42,0.06],[x*1.45,2.85,-1.77],black)
        }
        box([2.3,0.62,0.06],[0,1.62,-2.5],red)
        // Rampe de phares et gyrophare.
        let beam = SCNMaterial()
        beam.lightingModel = .constant
        beam.diffuse.contents = UIColor(red: 1,green: 0.95,blue: 0.78,alpha: 1)
        for x in stride(from: Float(-0.95),through: 0.95,by: 0.38) { box([0.26,0.15,0.1],[x,3.47,-1.42],beam,round: 0.03) }
        for x: Float in [-0.9,0.9] { box([0.32,0.2,0.08],[x,1.72,-2.56],beam,round: 0.05) }
        let flash = SCNMaterial()
        flash.lightingModel = .constant
        flash.diffuse.contents = UIColor(red: 1,green: 0.45,blue: 0.02,alpha: 1)
        let dome = SCNCylinder(radius: 0.12,height: 0.2); dome.materials = [flash]
        lamp.geometry = dome
        lamp.simdPosition = [0.75,3.5,0.15]
        lamp.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.25,duration: 0.32),.fadeOpacity(to: 1,duration: 0.12),.wait(duration: 0.2)])))
        root.addChildNode(lamp)
        // Échappement.
        tube([-0.95,1.9,0.75],[-0.95,3.05,0.75],0.08,steel)
        install(blade: [0,0,-3.35])
        install(tail: [0,0,Groomer.tail])
        root.enumerateHierarchy { node,_ in node.castsShadow = true; node.categoryBitMask = 1 }
    }

    /// Chenilles : galets et bande à barrettes qui défile.
    private func tracks() {
        let n = 64
        let image = UIGraphicsImageRenderer(size: CGSize(width: n,height: n)).image { ctx in
            UIColor(white: 0.07,alpha: 1).setFill(); ctx.fill(CGRect(x: 0,y: 0,width: n,height: n))
            UIColor(white: 0.62,alpha: 1).setFill(); ctx.fill(CGRect(x: 0,y: 8,width: n,height: 13))
            UIColor(white: 0.34,alpha: 1).setFill(); ctx.fill(CGRect(x: 0,y: 21,width: n,height: 5))
        }
        belt.lightingModel = .blinn
        belt.diffuse.contents = image
        belt.diffuse.wrapS = .repeat; belt.diffuse.wrapT = .repeat; belt.diffuse.mipFilter = .linear
        belt.specular.contents = UIColor(white: 0.3,alpha: 1)
        belt.isDoubleSided = true
        // Tour de la bande : plat dessous, relevé aux deux bouts.
        let loop: [(Float,Float)] = [(-2.2,0),(2.1,0),(2.55,0.14),(2.85,0.45),(2.85,0.8),(2.6,1.06),(2.2,1.16),(0,1.1),(-2.3,1.16),(-2.7,1.04),(-2.9,0.75),(-2.85,0.42),(-2.6,0.14),(-2.2,0)]
        var points = [SCNVector3](), uv = [CGPoint](), normals = [SCNVector3](), indices = [Int32]()
        for x: Float in [-1.62,1.62] {
            var along: Float = 0
            for i in 1..<loop.count {
                let a = loop[i-1], b = loop[i], l = hypot(b.0-a.0,b.1-a.1), m = Int32(points.count)
                let out = SCNVector3(0,-(b.0-a.0)/l,-(b.1-a.1)/l)
                for (p,v) in [(a,along),(b,along+l)] { for s: Float in [-0.62,0.62] {
                    points.append(SCNVector3(x+s,p.1,p.0)); uv.append(CGPoint(x: CGFloat(s),y: CGFloat(v/0.3)))
                    normals.append(out)
                } }
                indices += [m,m+1,m+2,m+1,m+3,m+2]
                along += l
            }
            for z in stride(from: Float(-2.15),through: 2.15,by: 0.86) {
                for s: Float in [-0.45,0.45] { tube([x+s-0.1,0.42,z],[x+s+0.1,0.42,z],0.38,black) }
            }
            box([1.15,0.1,4.9],[x,1.24,0],red)
        }
        let shape = SCNGeometry(sources: [.init(vertices: points),.init(normals: normals),.init(textureCoordinates: uv)],
                                elements: [SCNGeometryElement(indices: indices,primitiveType: .triangles)])
        shape.materials = [belt]
        root.addChildNode(SCNNode(geometry: shape))
    }

    private func install(blade at: SIMD3<Float>) {
        blade.simdPosition = at
        root.addChildNode(blade)
        // Lame cintrée à deux ailes.
        for (a,b) in [(SIMD3<Float>(-1.5,0,0),SIMD3<Float>(1.5,0,0)),([1.5,0,0],[2.75,0,-0.55]),([-2.75,0,-0.55],[-1.5,0,0])] {
            let middle = (a+b)/2, d = b-a
            for (y,z,tilt) in [(Float(0.2),Float(-0.1),Float(-0.35)),(0.6,0.02,0),(1,-0.08,0.4)] {
                let node = box([simd_length(d)+0.06,0.46,0.07],middle+[0,y,z],red,round: 0.02,on: blade)
                node.simdOrientation = simd_quatf(angle: -atan2(d.z,d.x),axis: [0,1,0])*simd_quatf(angle: tilt,axis: [1,0,0])
            }
            box([simd_length(d),0.1,0.1],middle+[0,0.02,-0.18],steel,round: 0.01,on: blade).simdOrientation = simd_quatf(angle: -atan2(d.z,d.x),axis: [0,1,0])
        }
        for x: Float in [-0.6,0.6] { tube([x,0.5,0.05],[x,0.85,1.1],0.09,dark,on: blade) }
        // Neige roulée devant la lame.
        let snow = SCNCapsule(capRadius: 0.5,height: 5.2)
        let white = SCNMaterial()
        white.lightingModel = .lambert
        white.diffuse.contents = UIColor(red: 0.94,green: 0.97,blue: 1,alpha: 1)
        white.shaderModifiers = [.geometry: """
        float r = sin(_geometry.position.y*5.0)*sin(_geometry.position.x*9.0+1.3)*cos(_geometry.position.z*8.0);
        _geometry.position.xyz += _geometry.normal*r*0.1;
        """]
        snow.materials = [white]
        roll.geometry = snow
        roll.simdPosition = [0,0.25,-0.5]
        roll.simdOrientation = simd_quatf(angle: .pi/2,axis: [0,0,1])
        blade.addChildNode(roll)
    }

    private func install(tail at: SIMD3<Float>) {
        tail.simdPosition = at
        root.addChildNode(tail)
        for x: Float in [-0.55,0.55] { tube([x,0.62,-0.2],[x,0.95,-1.85],0.1,dark,on: tail) }
        box([5.5,0.42,0.75],[0,0.48,-0.05],red,round: 0.14,on: tail)
        box([5.55,0.1,0.5],[0,0.74,-0.05],dark,on: tail)
        // Peigne souple qui dessine le velours.
        for i in 0..<14 {
            let flap = box([0.37,0.035,0.85],[-2.6+Float(i)*0.4,0.14,0.62],black,round: 0.01,on: tail)
            flap.simdOrientation = simd_quatf(angle: 0.13,axis: [1,0,0])
        }
        let dust = SCNNode()
        dust.simdPosition = [0,0.35,0.5]
        plume.emitterShape = SCNBox(width: 5.2,height: 0.1,length: 0.3,chamferRadius: 0)
        plume.birthLocation = .volume
        plume.emittingDirection = SCNVector3(0,0.5,1)
        plume.spreadingAngle = 32
        plume.particleVelocity = 1.6
        plume.particleLifeSpan = 0.6
        plume.particleSize = 0.09
        plume.particleSizeVariation = 0.06
        plume.birthRate = 0
        plume.particleColor = UIColor(white: 1,alpha: 0.24)
        plume.particleImage = Self.puff
        plume.isLocal = false
        dust.addParticleSystem(plume)
        tail.addChildNode(dust)
        let pipe = SCNNode()
        pipe.simdPosition = [-0.95,3.1,0.75]
        exhaust.emittingDirection = SCNVector3(0,1,0.25)
        exhaust.birthRate = 9
        exhaust.particleLifeSpan = 1.3
        exhaust.particleVelocity = 1.3
        exhaust.particleSize = 0.17
        exhaust.particleColor = UIColor(white: 0.25,alpha: 0.13)
        exhaust.particleImage = Self.puff
        exhaust.isLocal = false
        pipe.addParticleSystem(exhaust)
        root.addChildNode(pipe)
    }

    private static let puff = UIGraphicsImageRenderer(size: CGSize(width: 32,height: 32)).image { output in
        let colors = [UIColor.white.cgColor,UIColor.white.withAlphaComponent(0).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),colors: colors,locations: [0,1]) {
            output.cgContext.drawRadialGradient(g,startCenter: CGPoint(x: 16,y: 16),startRadius: 0,endCenter: CGPoint(x: 16,y: 16),endRadius: 16,options: [])
        }
    }

    func update(_ m: Groomer, dt: Float, fresh: Float) {
        travel += m.speed*dt
        // Une barrette tous les 30 cm. Le bas de la bande reste collé à la neige.
        belt.diffuse.contentsTransform = SCNMatrix4MakeTranslation(0,(travel/0.3).truncatingRemainder(dividingBy: 1),0)
        drop += ((m.tiller ? 1 : 0)-drop)*(1-exp(-5*dt))
        tail.simdEulerAngles.x = -(1-drop)*0.2
        tail.simdPosition.y = (1-drop)*0.55
        blade.simdPosition.y = (1-drop)*0.5
        let push = m.working ? min(1,fresh*1.5) : 0
        roll.simdScale = [0.25+0.75*push,1,0.25+0.75*push]
        roll.isHidden = push < 0.06
        plume.birthRate = m.working ? CGFloat(70+m.speed*55) : 0
        exhaust.birthRate = CGFloat(6+abs(m.lever)*26)
    }
}

/// Scène du mode dameuse. Les nœuds ne sont touchés que sur le fil principal.
@MainActor final class GroomStage {
    let view = SCNView()
    let plan: GroomPlan
    private let ground: GroomGround, scout: GroomScout, paver: GroomPaver
    private let base: Float, sky: SkiSky
    private let rig = SkiScene.Rig(), model = GroomModel()
    private let scene = SCNScene(), land = SCNNode(), tiles = SCNNode(), ribbons = SCNNode()
    private let tileSkin = SCNMaterial(), ribbonSkin = SCNMaterial()
    private var mountain: SCNMaterial?
    private var sector: GroomSector?, scouting = false
    private var nodes = [SIMD2<Int32>: SCNNode](), zone: SIMD2<Int32>?, paving = false
    private var stale = Set<SIMD2<Int32>>()
    private var strips = [Int: (node: SCNNode,center: SIMD2<Float>)](), laid = 0, weaving = false
    private var back = SIMD2<Float>(0,-1), eye = SIMD3<Float>.zero, tilt = simd_quatf(angle: 0,axis: [0,1,0]), height: Float = 0
    private var fresh = true
    private static let radius: Int32 = 3, strip = 60
    private(set) var ready = false
    var obstacles: [SIMD3<Float>] { sector?.obstacles ?? [] }

    init(plan: GroomPlan, scene kind: GroomScene, lifts: [Piste]) {
        self.plan = plan
        ground = GroomGround(plan,kind)
        base = ground.natural(.zero)
        sky = kind == .bumps ? .evening : .clear
        scout = GroomScout(plan,kind,base: base,lifts: lifts)
        paver = GroomPaver(plan,kind,base: base)
        view.scene = scene
        view.antialiasingMode = .multisampling2X
        view.contentScaleFactor = min(2,view.contentScaleFactor)
        view.isPlaying = true
        let root = scene.rootNode
        for node in [land,tiles,ribbons,model.root,rig.camera] { root.addChildNode(node) }
        rig.ridgeSun.light = SCNLight(); rig.ridgeSun.light?.type = .directional; rig.ridgeSun.light?.categoryBitMask = 2
        root.addChildNode(rig.ridgeSun)
        rig.sun.light = SCNLight()
        if let sun = rig.sun.light {
            sun.type = .directional; sun.categoryBitMask = 1
            sun.shadowMapSize = CGSize(width: 1536,height: 1536); sun.shadowRadius = 2; sun.shadowSampleCount = 8; sun.shadowBias = 1.6
            sun.automaticallyAdjustsShadowProjection = false; sun.orthographicScale = 34; sun.zNear = 1; sun.zFar = 200
        }
        root.addChildNode(rig.sun)
        rig.ambient.light = SCNLight(); rig.ambient.light?.type = .ambient
        root.addChildNode(rig.ambient)
        SkiSky.install(on: rig,root: root)
        sky.apply(to: scene,rig: rig)
        rig.sun.light?.intensity = kind == .bumps ? 1120 : 900
        let camera = SCNCamera()
        camera.zNear = 0.5; camera.zFar = 30500; camera.fieldOfView = 58
        camera.wantsHDR = true; camera.wantsExposureAdaptation = false
        camera.bloomIntensity = 0.3; camera.bloomThreshold = 1.05; camera.bloomBlurRadius = 9
        camera.saturation = 1.18; camera.contrast = 0.04; camera.exposureOffset = 0.2
        rig.camera.camera = camera
        view.pointOfView = rig.camera
        tileSkin.lightingModel = .lambert
        tileSkin.diffuse.contents = UIColor.white
        tileSkin.shaderModifiers = [.surface: SkiSky.pisteShader(bumps: kind == .bumps)]
        ribbonSkin.lightingModel = .lambert
        ribbonSkin.isDoubleSided = true
        ribbonSkin.diffuse.contents = SkiMarking.corduroy
        ribbonSkin.diffuse.wrapS = .repeat; ribbonSkin.diffuse.wrapT = .repeat
        ribbonSkin.diffuse.mipFilter = .linear; ribbonSkin.diffuse.maxAnisotropy = 8
        ribbonSkin.shaderModifiers = [.surface: SkiSky.groomShader,.geometry: SkiSky.ribbonShader]
        ribbonSkin.setValue(NSNumber(value: kind == .bumps ? 0.75 : 0.95),forKey: "lift")
        move(hole: [0,0,-1])
    }

    private func move(hole: SIMD3<Float>) {
        for material in [mountain,ribbonSkin] { material?.setValue(SCNVector3(hole),forKey: "hole") }
    }
    private var hole: SIMD3<Float> {
        guard let zone else { return [0,0,-1] }
        let side = Float(GroomField.side), c = (SIMD2(Float(zone.x),Float(zone.y))+0.5)*side
        return [c.x,c.y,(Float(Self.radius)+0.5)*side-0.02]
    }

    /// Hauteur d'appui des chenilles : la neige fraîche se tasse sous l'engin.
    private func rest(_ p: SIMD2<Float>, _ field: GroomField) -> Float {
        let near = plan.nearest(p), done = field.value(p)
        return ground.bench(p,near)-base+(done >= 0.999 ? GroomGround.packed : ground.raw(p,near)*0.5*(1-done)+GroomGround.packed*done)
    }

    /// Rendre la neige intacte.
    func clear() {
        strips.values.forEach { $0.node.removeFromParentNode() }
        strips = [:]; laid = 0
        stale = Set(nodes.keys)
    }

    /// Repartir d'un autre endroit : ne pas traverser la montagne en volant.
    func jump() { fresh = true }

    func update(_ shift: inout GroomShift, dt: Float) {
        let m = shift.machine, way = m.way, right = m.right
        // Appuis : moyenne sur la longueur de chaque chenille.
        func side(_ s: Float,_ from: Float,_ to: Float) -> Float {
            (0..<4).reduce(Float(0)) { $0+rest(m.place+right*s+way*(from+(to-from)*Float($1)/3),shift.field) }/4
        }
        let front = (side(-1.6,0.3,2.4)+side(1.6,0.3,2.4))/2, rear = (side(-1.6,-2.4,-0.3)+side(1.6,-2.4,-0.3))/2
        let l = side(-1.6,-2.2,2.2), r = side(1.6,-2.2,2.2)
        let ahead = simd_normalize(SIMD3(way.x*2.7,front-rear,way.y*2.7)), across = simd_normalize(SIMD3(right.x*3.2,r-l,right.y*3.2))
        let up = simd_normalize(simd_cross(across,ahead)), flat = simd_cross(ahead,up)
        let aim = simd_quatf(simd_float3x3(columns: (flat,up,-ahead))), goal = (front+rear)/2
        let blend = fresh ? 1 : 1-exp(-7*dt)
        tilt = simd_slerp(tilt,aim,blend); height += (goal-height)*(fresh ? 1 : 1-exp(-9*dt))
        let place = SIMD3(m.place.x,height,m.place.y)
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        model.root.simdPosition = place
        model.root.simdOrientation = tilt
        let untouched = 1-shift.field.value(m.place+way*3.8)
        model.update(m,dt: dt,fresh: untouched*(plan.nearest(m.place) == nil ? 0.4 : 0.6))

        // Caméra derrière l'engin, assez haute pour voir le velours.
        back = fresh ? way : simd_normalize(back+(way-back)*(1-exp(-2.1*dt)))
        let wide = view.bounds.width > view.bounds.height
        let far: Float = wide ? 13 : 18
        var spot = place-SIMD3(back.x,0,back.y)*far
        spot.y = place.y+(wide ? 5.4 : 8.2)
        spot.y = max(spot.y,ground.surface([spot.x,spot.z],shift.field)-base+2.2)
        eye = fresh ? spot : eye+(spot-eye)*(1-exp(-5*dt))
        let reach = m.place+back*(wide ? 12 : 7)
        let focus = SIMD3(reach.x,(ground.natural(reach)-base)*0.6+place.y*0.4+0.6,reach.y)
        rig.camera.simdPosition = eye
        rig.camera.simdLook(at: focus,up: [0,1,0],localFront: [0,0,-1])
        rig.dome.simdPosition = eye
        rig.shower.simdPosition = place
        let turn = rig.sun.simdOrientation, c = turn.inverse.act(place+SIMD3(way.x,0,way.y)*5), texel: Float = 68/1536
        rig.sun.simdPosition = turn.act([(c.x/texel).rounded()*texel,(c.y/texel).rounded()*texel,c.z+90])
        SCNTransaction.commit()
        let pace = SkiClock.framesPerSecond
        if view.preferredFramesPerSecond != pace { view.preferredFramesPerSecond = pace }
        fresh = false

        stale.formUnion(shift.clean())
        if !scouting, sector.map({ simd_distance($0.center,m.place) > 260 }) ?? true { explore(m.place) }
        if !paving { pave(m.place,shift.field) }
        if !weaving { weave(shift.marks) }
        for (_,s) in strips { s.node.isHidden = simd_distance(s.center,m.place) > 1300 }
    }

    private func explore(_ p: SIMD2<Float>) {
        scouting = true
        Task {
            let found = await scout.sector(p)
            if let found { mount(found) }
            scouting = false
        }
    }

    private func mount(_ s: GroomSector) {
        sector = s
        let w = s.world, nodes = SCNNode()
        let terrain = w.terrain.node(.white)
        terrain.categoryBitMask = 2
        terrain.castsShadow = false
        terrain.geometry?.firstMaterial?.shaderModifiers = [.surface: SkiSky.hollowShader]
        terrain.geometry?.firstMaterial?.setValue(SCNVector3(w.rock.x,w.rock.y,w.rock.z),forKey: "cliff")
        mountain = terrain.geometry?.firstMaterial
        move(hole: hole)
        nodes.addChildNode(terrain)
        let forest = w.forest.node(UIColor(red: 0.05,green: 0.27,blue: 0.2,alpha: 1))
        forest.geometry?.firstMaterial?.shaderModifiers = [.surface: SkiSky.firShader]
        nodes.addChildNode(forest)
        for (mesh,color) in [
            (w.snow,UIColor(red: 0.94,green: 0.975,blue: 1,alpha: 1)),(w.liftSteel,.darkGray),(w.liftLight,UIColor(red: 0.66,green: 0.7,blue: 0.74,alpha: 1)),
            (w.cabins,.systemRed),(w.timber,UIColor(red: 0.39,green: 0.24,blue: 0.17,alpha: 1)),(w.roofs,.white),
            (w.windows,UIColor(red: 0.98,green: 0.73,blue: 0.36,alpha: 1)),(w.eaves,UIColor(red: 0.23,green: 0.12,blue: 0.095,alpha: 1)),
            (w.raceWhite,.white),(w.finishDark,UIColor(red: 0.03,green: 0.07,blue: 0.14,alpha: 1)),(w.red,UIColor(red: 0.95,green: 0.035,blue: 0.14,alpha: 1)),
            (w.blue,.systemBlue),(w.markers,UIColor(red: 0,green: 0.61,blue: 0.26,alpha: 1)),(w.orange,UIColor(red: 1,green: 0.34,blue: 0,alpha: 1))] {
            nodes.addChildNode(mesh.node(color))
        }
        land.childNodes.forEach { $0.removeFromParentNode() }
        land.addChildNode(nodes)
        let light = w.sunlight(at: 0,evening: sky == .evening)
        rig.sun.light?.intensity = (sky == .evening ? 1120 : 900)*(0.35+0.65*light)
        ready = zone != nil
    }

    private func pave(_ p: SIMD2<Float>, _ field: GroomField) {
        let here = GroomField.key(Int(floor(p.x)),Int(floor(p.y))), r = Self.radius
        let inside = { (k: SIMD2<Int32>,c: SIMD2<Int32>) in abs(k.x-c.x) <= r && abs(k.y-c.y) <= r }
        // Un carreau d'avance suffit : ne pas bouger la zone pour un simple aller-retour.
        let moved = zone.map { abs($0.x-here.x) > 1 || abs($0.y-here.y) > 1 } ?? true
        let next = moved ? here : zone!
        var wanted = stale.filter { inside($0,next) }
        if moved { for x in -r...r { for z in -r...r { let k = next &+ [x,z]; if nodes[k] == nil { wanted.insert(k) } } } }
        stale = []
        guard moved || !wanted.isEmpty else { return }
        paving = true
        Task {
            var made = [GroomPaver.Tile]()
            for key in wanted { made.append(await paver.tile(key,field)) }
            for tile in made {
                let node = nodes[tile.key] ?? SCNNode()
                tile.geometry.materials = [tileSkin]
                node.geometry = tile.geometry
                if node.parent == nil {
                    node.simdPosition = [Float(tile.key.x)*32,0,Float(tile.key.y)*32]
                    tiles.addChildNode(node)
                    nodes[tile.key] = node
                }
            }
            if moved {
                zone = next
                for (key,node) in nodes where !inside(key,next) { node.removeFromParentNode(); nodes[key] = nil }
                move(hole: hole)
                ready = sector != nil
            }
            paving = false
        }
    }

    /// Rubans par tronçons de 60 repères. Seul le dernier est refait.
    private func weave(_ marks: [GroomShift.Mark]) {
        guard marks.count > laid else { return }
        let first = max(0,laid-1)/Self.strip, last = (marks.count-1)/Self.strip, count = marks.count
        weaving = true
        Task {
            for k in first...last {
                let from = max(0,k*Self.strip-1), to = min(count,(k+1)*Self.strip)
                guard let made = await paver.ribbon(Array(marks[from..<to]),from: from) else { continue }
                let node = strips[k]?.node ?? SCNNode()
                made.geometry.materials = [ribbonSkin]
                node.geometry = made.geometry
                node.castsShadow = false
                if node.parent == nil { ribbons.addChildNode(node) }
                strips[k] = (node,made.center)
            }
            laid = count
            weaving = false
        }
    }
}

extension SkiSky {
    /// Versant avec un trou carré, où les carreaux au mètre prennent le relais.
    static let hollowShader = snowShader
        .replacingOccurrences(of: "float3 cliff;\n",with: "float3 cliff;\nfloat3 hole;\n")
        .replacingOccurrences(of: "// Érosion ancrée au terrain.",with: "if (max(abs(p.x-hole.x),abs(p.z-hole.y)) < hole.z) { discard_fragment(); }\n// Érosion ancrée au terrain.")

    /// Loin de l'engin, la neige intacte est dessinée plus haut : relever le ruban.
    static let ribbonShader = """
    #pragma arguments
    float3 hole;
    float lift;
    #pragma body
    float4 w = scn_node.modelTransform * _geometry.position;
    float edge = max(abs(w.x-hole.x),abs(w.z-hole.y))-hole.z;
    _geometry.position.y += lift*smoothstep(-9.0,1.0,edge);
    """

    /// Neige à travailler. Sommet : part damée, hauteur de la neige, creux ou crête.
    static func pisteShader(bumps: Bool) -> String { """
    #pragma body
    float3 p = (scn_frame.inverseViewTransform * float4(_surface.position,1.0)).xyz;
    float range = length(_surface.position);
    float3 snow = _surface.diffuse.rgb;
    float rough = 1.0-snow.r;
    float2 q = p.xz+0.5*sin(p.zx*0.31);
    float2 wave = float2(cos(q.x*3.1+1.9*sin(q.y*1.3)),cos(q.y*2.3+1.6*sin(q.x*1.7)))*0.06;
    wave += float2(cos(q.x*0.9+0.7*sin(q.y*0.43)),cos(q.y*0.74-0.8*sin(q.x*0.37)))*\(bumps ? "0.03" : "0.13");
    wave += float2(sin(p.x*11.0+3.0*sin(p.z*4.1)),sin(p.z*9.0+3.0*sin(p.x*5.3)))*\(bumps ? "0.07" : "0.02")*(1.0-smoothstep(10.0,40.0,range));
    wave *= rough*(1.0-smoothstep(45.0,140.0,range));
    float3 tilt = (scn_frame.viewTransform * float4(-wave.x,0.0,-wave.y,0.0)).xyz;
    _surface.normal = normalize(_surface.normal+tilt);
    // Creux tassés et bleutés, crêtes blanches.
    float crest = clamp(snow.b*0.55+snow.g*0.45,0.0,1.0);
    float3 worked = float3(0.9,0.935,0.985);
    float3 wild = \(bumps ? "mix(float3(0.56,0.67,0.88),float3(1.0),smoothstep(0.25,0.72,crest))" : "float3(0.965,0.982,1.0)*(0.97+0.03*clamp((wave.x+wave.y)*6.0,-1.0,1.0))");
    float3 color = mix(worked,wild,rough);
    // Bord du passage : petit bourrelet à l'ombre.
    color *= 1.0-0.16*(1.0-abs(2.0*snow.r-1.0));
    _surface.diffuse.rgb = color;
    float2 cell = floor(p.xz*26.0);
    float2 h = fract(sin(float2(dot(cell,float2(12.99,78.23)),dot(cell,float2(39.35,11.13))))*43758.5);
    float2 inside = fract(p.xz*26.0)-0.25-0.5*h;
    float glint = fract(h.x*9.0+dot(normalize(_surface.position),float3(7.0,11.0,5.0))*2.0);
    float spark = step(0.94,h.y)*smoothstep(0.7,1.0,glint)*(1.0-smoothstep(0.02,0.16,length(inside)));
    _surface.emission.rgb += float3(0.75,0.85,1.0)*spark*(1.0-smoothstep(9.0,30.0,range));
    """ }
}
