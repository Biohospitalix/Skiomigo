import SceneKit
import simd

typealias MountainPoint = SIMD3<Float>

/// Géométrie en mètres. L'est est +X, l'altitude +Y et le sud +Z.
struct SkiWorld {
    struct Frame {
        let center, right: MountainPoint
        func lane(_ offset: Double) -> MountainPoint { center + right * Float(offset) * 9 }
    }

    struct Mesh {
        var positions = [SCNVector3]()
        var uv = [CGPoint]()
        // Nature du sol par sommet : forêt, sol nu, eau. Vide pour les autres volumes.
        var ground = [SIMD4<Float>]()
        var normals = [SCNVector3]()
        mutating func triangle(_ a: MountainPoint, _ b: MountainPoint, _ c: MountainPoint) {
            let raw = simd_cross(b-a,c-a)
            guard simd_length_squared(raw) > 0.00001 else { return }
            let n = simd_normalize(raw)
            for p in [a,b,c] {
                positions.append(SCNVector3(p.x,p.y,p.z))
                normals.append(SCNVector3(n.x,n.y,n.z))
            }
        }
        mutating func quad(_ a: MountainPoint, _ b: MountainPoint, _ c: MountainPoint, _ d: MountainPoint) {
            triangle(a,b,c)
            triangle(a,c,d)
        }
        mutating func cone(_ p: MountainPoint, height: Float, radius: Float) {
            let top = p + MountainPoint(0,height,0)
            for i in 0..<5 {
                let a = Float(i)*2*Float.pi/5, b = Float(i+1)*2*Float.pi/5
                triangle(p+MountainPoint(cos(a)*radius,0,sin(a)*radius), top,
                         p+MountainPoint(cos(b)*radius,0,sin(b)*radius))
            }
        }
        /// Étage de sapin. Normales inclinées vers le haut pour un volume doux.
        mutating func tier(_ foot: MountainPoint, height: Float, radius: Float, turn: Float, sides: Int = 7) {
            let top = foot+MountainPoint(0,height,0)
            func rim(_ i: Int) -> (MountainPoint,MountainPoint) {
                let a = turn+Float(i%sides)*2*Float.pi/Float(sides)
                let r = radius*(0.9+0.16*sin(a*3+turn*5))
                return (foot+MountainPoint(cos(a)*r,-radius*0.1*abs(sin(a*2+turn)),sin(a)*r),
                        simd_normalize(MountainPoint(cos(a),0.55,sin(a))))
            }
            for i in 0..<sides {
                let (p,n) = rim(i), (q,m) = rim(i+1)
                positions += [SCNVector3(p),SCNVector3(top),SCNVector3(q)]
                normals += [SCNVector3(n),SCNVector3(simd_normalize(n+m)),SCNVector3(m)]
            }
        }
        mutating func beam(_ a: MountainPoint, _ b: MountainPoint, _ radius: Float) {
            let axis = b-a
            guard simd_length_squared(axis) > 0.001 else { return }
            let direction = simd_normalize(axis)
            let x = simd_normalize(simd_cross(direction, abs(direction.y) > 0.9 ? MountainPoint(1,0,0) : MountainPoint(0,1,0))) * radius
            let y = simd_cross(direction,x)
            quad(a-x-y,b-x-y,b+x-y,a+x-y)
            quad(a-x+y,a+x+y,b+x+y,b-x+y)
            quad(a-x-y,a-x+y,b-x+y,b-x-y)
            quad(a+x-y,b+x-y,b+x+y,a+x+y)
            quad(b-x-y,b-x+y,b+x+y,b+x-y)
            quad(a-x-y,a+x-y,a+x+y,a-x+y)
        }

        // Une seule normale par sommet, partagée par toutes les faces du
        // versant. Aucun changement de matériau à la frontière des cellules.
        mutating func soften() {
            var sums = [MountainPoint:MountainPoint]()
            sums.reserveCapacity(positions.count/5)
            for i in positions.indices {
                sums[MountainPoint(positions[i]),default:.zero] += MountainPoint(normals[i])
            }
            for i in positions.indices {
                let key = MountainPoint(positions[i])
                guard let sum = sums[key], simd_length_squared(sum) > 0.001 else { continue }
                let n = simd_normalize(sum)
                normals[i] = SCNVector3(n.x,n.y,n.z)
            }
        }

        func node(_ color: UIColor) -> SCNNode {
            guard !positions.isEmpty else { return SCNNode() }
            let element = SCNGeometryElement(data: nil, primitiveType: .triangles,
                                             primitiveCount: positions.count/3, bytesPerIndex: 0)
            var sources: [SCNGeometrySource] = [.init(vertices: positions), .init(normals: normals)]
            if uv.count == positions.count { sources.append(.init(textureCoordinates: uv)) }
            if ground.count == positions.count {
                sources.append(SCNGeometrySource(data: ground.withUnsafeBytes { Data($0) },semantic: .color,vectorCount: ground.count,
                                                 usesFloatComponents: true,componentsPerVector: 4,bytesPerComponent: 4,
                                                 dataOffset: 0,dataStride: MemoryLayout<SIMD4<Float>>.stride))
            }
            let geometry = SCNGeometry(sources: sources, elements: [element])
            let material = SCNMaterial()
            material.diffuse.contents = color
            material.isDoubleSided = true
            material.lightingModel = .lambert
            geometry.materials = [material]
            return SCNNode(geometry: geometry)
        }
    }

    let powder: Bool
    private(set) var moguls: SkiMoguls?
    /// Teinte des parois selon le massif.
    let rock: MountainPoint
    var finishDark = Mesh(), raceWhite = Mesh()
    var timber = Mesh(), roofs = Mesh(), windows = Mesh(), eaves = Mesh()
    let frames: [Frame]
    let length: Double
    var terrain = Mesh(), snow = Mesh(), shoulder = Mesh(), nets = Mesh(), dye = Mesh(), ramps = Mesh(), forest = Mesh()
    var liftSteel = Mesh(), liftLight = Mesh(), cabins = Mesh(), groomed = Mesh()
    private(set) var place = FinishPlace.wild
    var markers = Mesh(), orange = Mesh()
    let marking: (String,Difficulty)
    let markerCount: Int
    let exposure: [SIMD2<Float>]
    /// Pieds des pylônes dessinés : des obstacles pour la dameuse.
    var pylons = [MountainPoint]()

    func sunlight(at distance: Double, evening: Bool) -> CGFloat {
        let t = min(1,max(0,distance/length))*Double(exposure.count-1)
        let i = min(Int(t),exposure.count-2)
        let value = exposure[i]+(exposure[i+1]-exposure[i])*Float(t-Double(i))
        return CGFloat(evening ? value.y : value.x)
    }
    var red = Mesh(), blue = Mesh(), edge = Mesh()

    var triangles: Int {
        [terrain,snow,shoulder,ramps,nets,dye,forest,liftSteel,liftLight,cabins,groomed,markers,orange,red,blue,edge,
         timber,roofs,windows,eaves,finishDark,raceWhite].reduce(0) { $0+$1.positions.count/3 }
    }

    func frame(_ distance: Double) -> Frame {
        let pos = Float(min(1,max(0,distance/length))) * Float(frames.count-1)
        let i = min(frames.count-2,Int(pos))
        let a = frames[i], b = frames[i+1], t = pos-Float(i)
        return Frame(center: a.center+(b.center-a.center)*t, right: a.right+(b.right-a.right)*t)
    }

    init?(course: SkiCourse, lifts: [Piste], facts: [String: LiftFacts] = [:], marking: (String,Difficulty)) {
        self.marking = marking
        markerCount = course.markerCount
        let dem = SkiTerrain(course.track[0])
        let first = course.point(at: 0)
        guard course.length > 35, let base = dem.height(first.east,-first.north),
              abs(base-first.altitude) < 180 else { return nil }
        let startPoint = course.track[0]
        powder = course.powder
        moguls = course.moguls
        rock = Self.rock(startPoint.lat,startPoint.lon)
        length = course.length
        let centers = dem.pisteCenters(course,base: base)
        let count = centers.count-1
        var ribbon = [Frame]()
        for i in 0...count {
            let a = centers[max(0,i-2)], b = centers[min(count,i+2)]
            let right = MountainPoint(a.z-b.z,0,b.x-a.x)
            ribbon.append(Frame(center: centers[i], right: simd_length_squared(right) > 0.01 ?
                                simd_normalize(right) : MountainPoint(1,0,0)))
        }
        // Dévers réel du versant, lissé sur une trentaine de mètres. Le damage
        // en conserve une partie, l'axe garde son altitude.
        let bank = ribbon.map { f -> Float in
            let l = f.center-f.right*14, r = f.center+f.right*14
            guard let a = dem.height(Double(l.x),Double(l.z)), let b = dem.height(Double(r.x),Double(r.z)) else { return 0 }
            return max(-0.16,min(0.16,Float(b-a)/28*0.6))
        }
        for i in 0...count {
            let window = bank[max(0,i-9)...min(count,i+9)]
            ribbon[i] = Frame(center: ribbon[i].center,
                              right: ribbon[i].right+MountainPoint(0,window.reduce(0,+)/Float(window.count),0))
        }
        frames = ribbon
        // Prolonger le damage de 36 m aux deux bouts, dans la continuité de la
        // pente puis vers le relief, pour que l'arrivée ne bute pas sur un replat.
        func extend(_ end: Frame, _ inner: Frame) -> [Frame] {
            let flat = MountainPoint(end.center.x-inner.center.x,0,end.center.z-inner.center.z)
            guard simd_length(flat) > 0.1 else { return [] }
            let step = simd_normalize(flat)*3
            let fall = max(-1.8,min(1.8,(end.center.y-inner.center.y)/simd_length(flat)*3))
            return (1...12).map { k in
                let t = Float(k)
                var p = end.center+step*t
                let natural = Float((dem.height(Double(p.x),Double(p.z)) ?? base)-base)
                let along = end.center.y+fall*t, w = t/12
                p.y = along+(max(along-4,min(along+4,natural))-along)*w*w
                return Frame(center: p,right: end.right)
            }
        }
        let full = extend(ribbon[0],ribbon[min(4,count)]).reversed()+ribbon+extend(ribbon[count],ribbon[max(0,count-4)])
        var light = [SIMD2<Float>]()
        let samples = min(480,max(2,Int(ceil(course.length/14))))
        for i in 0...samples {
            if Task.isCancelled { return nil }
            let point = centers[Int((Double(i*count)/Double(samples)).rounded())]
            func visibility(_ sun: MountainPoint) -> Float {
                SkiSun.visibility(toward:sun) { dx,dz in
                    guard let height = dem.height(Double(point.x)+dx,Double(point.z)+dz) else { return nil }
                    return height-base-Double(point.y)
                }
            }
            light.append([visibility(SkiSun.morning),visibility(SkiSun.evening)])
        }
        exposure = light
        // Coordonnées du terrain environnant et zone de raccord de la piste damée.
        let xs = centers.map(\.x), zs = centers.map(\.z)
        func ticks(_ values: [Float]) -> [Float] {
            let lo = values.min()! - 160, hi = values.max()! + 160
            let step = max(8,(hi-lo)/280)
            var grid = Array(stride(from: lo, through: hi, by: step))
            // Jusqu'à 520 m du tracé. Au-delà, voir panorama.
            for i in 1...24 {
                let d = Float(i*i)*0.625
                grid.append(lo-d)
                grid.append(hi+d)
            }
            return grid.sorted()
        }
        let xx = ticks(xs), zz = ticks(zs)
        var road = [Int: [Int]]()
        func key(_ x: Float, _ z: Float) -> Int { Int(floor(x/32))*100000 + Int(floor(z/32)) }
        for (i,f) in full.enumerated() {
            for dx in -2...2 {
                for dz in -2...2 {
                    road[key(f.center.x,f.center.z)+dx*100000+dz, default: []].append(i)
                }
            }
        }
        // Distance à l'axe et altitude du damage au plus près, par projection
        // sur les deux segments voisins du point le plus proche.
        func axis(_ x: Float, _ z: Float) -> (distance: Float, height: Float)? {
            guard let near = road[key(x,z)] else { return nil }
            var best = Float.infinity, index = 0
            for i in near {
                let c = full[i].center
                let d = (c.x-x)*(c.x-x)+(c.z-z)*(c.z-z)
                if d < best { best = d; index = i }
            }
            var result = (distance: Float.infinity,height: Float(0))
            for i in [index-1,index] where i >= 0 && i < full.count-1 {
                let a = full[i], b = full[i+1], along = b.center-a.center
                let span = along.x*along.x+along.z*along.z
                let t = span > 0.0001 ? max(0,min(1,((x-a.center.x)*along.x+(z-a.center.z)*along.z)/span)) : 0
                let c = a.center+along*t, right = a.right+(b.right-a.right)*t
                let d = hypot(c.x-x,c.z-z)
                if d < result.distance {
                    let side = max(-11,min(11,(x-c.x)*right.x+(z-c.z)*right.z))
                    result = (d,c.y+right.y*side)
                }
            }
            return result
        }
        func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
            let t = max(0,min(1,(x-a)/(b-a)))
            return t*t*(3-2*t)
        }
        // La piste épouse le versant. De 11 à 34 m de l'axe, le damage
        // rejoint l'altitude du relief au lieu de surplomber un remblai.
        func surface(_ x: Float, _ z: Float, _ near: (distance: Float, height: Float)?) -> Float {
            let natural = Float((dem.height(Double(x),Double(z)) ?? base-650)-base)
            guard let near, near.distance < 34 else { return natural }
            return near.height+(natural-near.height)*smooth(11.2,34,near.distance)
        }
        var buildings = [Int: [MountainPoint]]()
        var sizes = [MountainPoint]()
        var heights = [Float]()
        // Vrais bâtiments, les plus proches de la piste d'abord. Hauteur courante
        // d'un chalet quand elle n'est pas connue.
        let reach = MountainPoint(1000,0,1000), lowest = MountainPoint(xs.min()!,0,zs.min()!)-reach, highest = MountainPoint(xs.max()!,0,zs.max()!)+reach
        let axes = stride(from: 0,to: centers.count,by: 12).map { SIMD2(centers[$0].x,centers[$0].z) }
        let east = 111320*cos(startPoint.lat * .pi/180)
        var gares = [SIMD2<Float>]()
        for lift in lifts {
            for end in [lift.coordinates.first,lift.coordinates.last].compactMap({ $0 }) {
                gares.append([Float((end.longitude-startPoint.lon)*east),Float((startPoint.lat-end.latitude)*110540)])
            }
        }
        var real = [(building: SkiTerrain.Building,away: Float)]()
        for b in dem.buildings([Double(lowest.x),Double(lowest.z)],[Double(highest.x),Double(highest.z)]) {
            let spot = SIMD2<Float>(b.east,b.south)
            // La gare est déjà dessinée avec sa remontée.
            if gares.contains(where: { simd_distance($0,spot) < 16 }) { continue }
            real.append((b,axes.reduce(Float.infinity) { min($0,simd_distance_squared($1,spot)) }))
        }
        real.sort { $0.away < $1.away }
        for (b,_) in real.prefix(900) {
            guard let i = xx.firstIndex(where: { $0 >= b.east }),
                  let j = zz.firstIndex(where: { $0 >= b.south }), i > 0, j > 0 else {
                // Au-delà de la grille fine, posé sur le panorama.
                if let y = dem.height(Double(b.east),Double(b.south)) {
                    chalet([b.east,Float(y-base)-0.5,b.south],[b.length,b.width,b.turn],b.height > 0 ? b.height : min(8,4+b.width*0.25))
                }
                continue
            }
            buildings[j*xx.count+i,default: []].append([b.east,Float(sizes.count),b.south])
            sizes.append([b.length,b.width,b.turn])
            heights.append(b.height > 0 ? b.height : min(8,4+b.width*0.25))
        }
        var previous = [MountainPoint]()
        var seed: UInt64 = 37
        func random() -> Float {
            seed = seed &* 6364136223846793005 &+ 1
            return Float(seed >> 40)/16777216
        }
        // Hors masque IGN, illustrer les étages boisés par des bosquets
        // déterministes. Limiter le nombre de sapins des très longs parcours.
        let treeLine = Float(2130 - max(0,startPoint.lat-46)*93)
        var trees = 0
        // Une piste tout entière au-dessus de la forêt n'a aucun sapin. Plus bas,
        // les derniers arbres sont petits et clairsemés, pas une futaie.
        let bare = course.vertices.allSatisfy { $0.altitude > 2050 }
        func cover(_ p: MountainPoint) -> Float { bare ? 0 : min(1,max(0,(2150-p.y-Float(base))/350)) }
        // Vraie forêt : dense au bord de la piste, éclaircie au loin pour tenir
        // un nombre d'arbres que le téléphone dessine sans chauffer.
        var groves = 0
        for z in zz where z > lowest.z+800 && z < highest.z-800 {
            for x in xx where x > lowest.x+800 && x < highest.x-800 && dem.forest(Double(x),Double(z)) { groves += 1 }
        }
        let thinning = min(1,3000/max(1,Float(groves)*0.48))
        func wooded(_ p: MountainPoint, _ a: MountainPoint, _ b: MountainPoint) -> Bool {
            if dem.surveyed(Double(p.x),Double(p.z)) { return dem.forest(Double(p.x),Double(p.z)) }
            if let land = dem.land(Double(p.x),Double(p.z)) { return trees < 3400 && land[0] > 0.5 }
            guard course.profiled, trees < 3400, p.y+Float(base) < treeLine+65*sin(p.x*0.017),
                  abs(p.y-a.y) < (p.z-a.z)*0.82, abs(p.y-b.y) < (p.x-b.x)*0.82 else { return false }
            let grove = sin(0.041*p.x+0.013*p.z) + cos(0.019*p.x-0.037*p.z)
            return grove+0.66*sin(0.083*p.z+0.091*p.x) > -0.19
        }
        // Nature du sol par sommet du relief. Dans les vallées basses, la neige ne
        // tient plus, toujours bien en dessous de la piste.
        var soil = [MountainPoint: SIMD4<Float>]()
        soil.reserveCapacity(300_000)
        let lowland = Float(min(900,course.vertices.map(\.altitude).min()!-200)*max(0,min(1,(58-startPoint.lat)/8))-base)
        let cell = max(8,max(xs.max()!-xs.min()!,zs.max()!-zs.min()!)/280)
        for (j,z) in zz.enumerated() {
            if Task.isCancelled { return nil }
            var row = [MountainPoint]()
            for (i,x) in xx.enumerated() {
                let near = axis(x,z)
                let nearest = near.map { $0.distance*$0.distance } ?? 10000
                // Sous les accotements fins, abaisser la grille plus large.
                let sink = max(1.7,cell*0.17)*(1-smooth(20,31,near?.distance ?? 100))
                let y = surface(x,z,near)-sink
                let p = MountainPoint(x,y,z)
                var land = dem.land(Double(x),Double(z)) ?? .zero
                if dem.surveyed(Double(x),Double(z)) { land[0] = dem.forest(Double(x),Double(z)) ? 1 : 0 }
                soil[p] = land*smooth(22,50,near?.distance ?? 100)
                if i > 0, !previous.isEmpty {
                    let a = previous[i-1], b = previous[i], c = row[i-1]
                    // Ancrer chaque volume sur le triangle réellement affiché.
                    if let houses = buildings[j*xx.count+i] {
                        for house in houses {
                            // Aucun mur sur la piste du jeu, plus large que la vraie.
                            let size = sizes[Int(house.y)]
                            guard (axis(house.x,house.z)?.distance ?? 100) > 15+max(size.x,size.y)/2 else { continue }
                            let u = (house.x-a.x)/(b.x-a.x), v = (house.z-a.z)/(c.z-a.z)
                            let y = u > v ? a.y+(b.y-a.y)*u+(p.y-b.y)*v : a.y+(c.y-a.y)*v+(p.y-c.y)*u
                            let k = Int(house.y)
                            chalet([house.x,y,house.z],sizes[k],heights[k])
                        }
                    }
                    terrain.quad(a,c,p,b)
                    if nearest > 484, p.z-b.z < 22, p.x-c.x < 22, p.z-b.z > 3, p.x-c.x > 3,
                       random() < 0.48*cover(p)*(nearest < 10000 ? 1 : thinning), wooded(p,b,c) {
                        trees += 1
                        let height = (6+random()*11)*(0.35+0.65*cover(p))
                        // Éviter les alignements tout en restant sur la face du maillage.
                        let root = p+(a-p)*(random()*0.22)+(b-p)*(random()*0.19)-MountainPoint(0,1.3,0)
                        if nearest < 1900 {
                            // Silhouette détaillée près de la piste.
                            let turn = random()*6
                            timber.beam(root,root+MountainPoint(0,height*0.3,0),height*0.018)
                            for k in 0..<4 {
                                let t = Float(k), r = height*(0.225-t*0.045)
                                let foot = root+MountainPoint(0,height*(0.17+t*0.19),0)
                                forest.tier(foot,height: height*0.36,radius: r,turn: turn+t*1.3)
                                snow.tier(foot+MountainPoint(0,height*0.15,0),height: height*0.222,radius: r*0.62,turn: turn+t*1.3)
                            }
                        } else {
                            forest.tier(root,height: height*0.78,radius: height*0.23,turn: 0,sides: 5)
                            forest.tier(root+MountainPoint(0,height*0.32,0),height: height*0.68,radius: height*0.17,turn: 1,sides: 5)
                            snow.tier(root+MountainPoint(0,height*0.41,0),height: height*0.33,radius: height*0.161,turn: 1,sides: 5)
                            snow.tier(root+MountainPoint(0,height*0.69,0),height: height*0.33,radius: height*0.098,turn: 1,sides: 5)
                        }
                    }
                }
                row.append(p)
            }
            previous = row
        }
        panorama(dem,base: base,low: [xx.first!,zz.first!],high: [xx.last!,zz.last!],soil: &soil)
        if Task.isCancelled { return nil }
        terrain.soften()
        terrain.ground.reserveCapacity(terrain.positions.count)
        terrain.uv.reserveCapacity(terrain.positions.count)
        for q in terrain.positions {
            let land = soil[MountainPoint(q)] ?? .zero
            terrain.ground.append([land[0],1-smooth(lowland-350,lowland,q.y),land[1],1])
            terrain.uv.append(CGPoint(x: CGFloat(land[2]),y: CGFloat(land[3])))
        }
        let lanes: [Double] = [1.22,1.5,1.85,2.3,2.8,3.3,3.9]
        for side in [-1.0,1.0] {
            var before = [MountainPoint]()
            for f in full {
                let strip = lanes.enumerated().map { i,lane -> MountainPoint in
                    var p = f.lane(side*lane)
                    if i > 0 {
                        let near = axis(p.x,p.z)
                        p.y = surface(p.x,p.z,near)-(i == lanes.count-1 ? 0.7 : 0)
                        // À l'intérieur d'un virage serré, la bande se replie sur la piste : l'enfoncer dessous.
                        if let near, near.distance < Float(lane*9)-0.5 {
                            p.y -= 2*max(0,min(1,(13.5-near.distance)/2.5))
                        }
                    }
                    return p
                }
                if !before.isEmpty {
                    for i in 1..<lanes.count {
                        if side > 0 { shoulder.quad(before[i-1],before[i],strip[i],strip[i-1]) }
                        else { shoulder.quad(before[i],before[i-1],strip[i-1],strip[i]) }
                    }
                }
                before = strip
            }
        }
        shoulder.soften()
        shoulder.uv = [CGPoint](repeating: .zero,count: shoulder.positions.count)
        shoulder.ground = [SIMD4<Float>](repeating: [0,0,0,1],count: shoulder.positions.count)
        let finish = frames[frames.count-1]
        for i in 1..<full.count {
            let a = full[i-1], b = full[i]
            // Des bandes étroites évitent qu’une diagonale de 22 m traverse
            // les skis dans les dévers et aux changements de pente.
            for strip in course.moguls == nil ? -6..<6 : 0..<0 {
                let left = Double(strip)*1.22/6, right = Double(strip+1)*1.22/6
                let v = course.length/Double(count)/5
                let l = left*9/4, r = right*9/4
                let near = Double(i-1)*v, far = Double(i)*v
                let before = groomed.positions.count
                groomed.triangle(a.lane(left),a.lane(right),b.lane(right))
                if groomed.positions.count > before {
                    groomed.uv += [CGPoint(x:l,y:near),CGPoint(x:r,y:near),CGPoint(x:r,y:far)]
                }
                let middle = groomed.positions.count
                groomed.triangle(a.lane(left),b.lane(right),b.lane(left))
                if groomed.positions.count > middle {
                    groomed.uv += [CGPoint(x:l,y:near),CGPoint(x:r,y:far),CGPoint(x:l,y:far)]
                }
            }
            // Pas de bourrelet de dameuse sur une piste en neige profonde.
            for side in course.powder ? [] : [-1.0,1.0] {
                let outside = side*1.22
                func crest(_ f: Frame, _ index: Int) -> MountainPoint {
                    let h = 0.28+0.12*sin(Float(index)*0.63+Float(side))
                    return f.lane(side*1.19)+MountainPoint(0,h,0)
                }
                let ca = crest(a,i-1), cb = crest(b,i)
                let inner = a.lane(side*1.08), next = b.lane(side*1.08)
                if side > 0 {
                    edge.quad(inner,ca,cb,next)
                    snow.quad(ca,a.lane(outside),b.lane(outside),cb)
                } else {
                    edge.quad(next,cb,ca,inner)
                    snow.quad(cb,b.lane(outside),a.lane(outside),ca)
                }
            }
        }
        if let moguls = course.moguls {
            // Un point tous les 90 cm environ : chaque bosse a son volume et son ombre.
            let lead = full.count > ribbon.count ? Double((full.count-ribbon.count)/2) : 0
            let strips = 24, spacing = course.length/Double(count), steps = max(1,Int((spacing/0.9).rounded(.up)))
            var before = [(MountainPoint,CGPoint)]()
            for i in 0..<(full.count-1)*steps+1 {
                if Task.isCancelled { return nil }
                let k = min(full.count-2,i/steps), t = Double(i-k*steps)/Double(steps)
                let a = full[k], b = full[k+1]
                let f = Frame(center: a.center+(b.center-a.center)*Float(t),right: a.right+(b.right-a.right)*Float(t))
                let d = (Double(k)+t-lead)*spacing
                let row = (0...strips).map { s -> (MountainPoint,CGPoint) in
                    let lane = (Double(s)/Double(strips)*2-1)*1.22, bump = moguls.height(d,lane: lane)
                    return (f.lane(lane)+MountainPoint(0,Float(bump.rise),0),CGPoint(x: bump.crest,y: min(1,moguls.size(at: d)*3)*(1-SkiMoguls.smooth(7.4,10,abs(lane*9)))))
                }
                if !before.isEmpty {
                    for s in 0..<strips {
                        let p = before[s], q = before[s+1], r = row[s+1], o = row[s]
                        for face in [[p,q,r],[p,r,o]] {
                            let start = groomed.positions.count
                            groomed.triangle(face[0].0,face[1].0,face[2].0)
                            if groomed.positions.count > start { groomed.uv += face.map(\.1) }
                        }
                    }
                }
                before = row
            }
        }
        groomed.soften()
        let vertical = MountainPoint(0,1,0)
        // Ligne bleue des traceurs, en tirets entre les portes.
        var next = 0
        for n in 0..<(course.event == .free ? 0 : Int(max(0,(course.gates.last?.distance ?? 0)-8)/3)) {
            let from = 8+Double(n)*3
            while next < course.gates.count-1 && course.gates[next].distance <= from { next += 1 }
            func spot(_ d: Double, _ x: Double) -> MountainPoint {
                let i = course.gates[next].distance > d || next == course.gates.count-1 ? next : next+1
                let lane = SkiRound.line(course,at: d,next: i)+x
                return frame(d).lane(lane)+vertical*Float(0.03+course.ramp(at: d,lane: lane))
            }
            dye.quad(spot(from,-0.007),spot(from,0.007),spot(from+1.7,0.007),spot(from+1.7,-0.007))
        }
        // Tremplins taillés dans la neige, lèvre et bords tracés en bleu.
        for gate in course.gates {
            guard let start = gate.jump else { continue }
            let half = SkiCourse.Ramp.halfWidth, steps = 10
            func at(_ i: Int, _ x: Double, _ up: Float = 0) -> MountainPoint {
                let along = SkiCourse.Ramp.length*Double(i)/Double(steps)
                return frame(start+along).lane(gate.offset+x)+vertical*(Float(SkiCourse.Ramp.height(along))+up)
            }
            for i in 0..<steps {
                ramps.quad(at(i,-half),at(i,half),at(i+1,half),at(i+1,-half))
                for side in [-1.0,1.0] {
                    let low = frame(start+SkiCourse.Ramp.length*Double(i)/Double(steps)).lane(gate.offset+side*(half+0.035))-vertical*0.1
                    let next = frame(start+SkiCourse.Ramp.length*Double(i+1)/Double(steps)).lane(gate.offset+side*(half+0.035))-vertical*0.1
                    ramps.quad(low,at(i,side*half),at(i+1,side*half),next)
                    if !course.powder { dye.quad(at(i,side*half,0.02),at(i,side*(half-0.014),0.02),at(i+1,side*(half-0.014),0.02),at(i+1,side*half,0.02)) }
                }
            }
            let lip = frame(start+SkiCourse.Ramp.length)
            ramps.quad(at(steps,-half),at(steps,half),lip.lane(gate.offset+half)-vertical*0.1,lip.lane(gate.offset-half)-vertical*0.1)
            // Une bosse naturelle n'a ni traits bleus ni jalons.
            if course.powder { continue }
            for k in 0..<2 {
                let a = SkiCourse.Ramp.length-0.35-Double(k)*0.9
                func bar(_ d: Double, _ x: Double) -> MountainPoint {
                    frame(start+d).lane(gate.offset+x)+vertical*Float(SkiCourse.Ramp.height(d)+0.022)
                }
                dye.quad(bar(a,-half),bar(a,half),bar(a+0.3,half),bar(a+0.3,-half))
            }
            for side in [-1.0,1.0] {
                let foot = at(steps,side*(half+0.03))
                orange.beam(foot-vertical*0.9,foot+vertical*0.75,0.03)
            }
        }
        // Bosses naturelles : la cassure du relief, soulignée en travers comme
        // le font les traceurs, pour la voir venir à temps.
        for bump in course.snow == .groomed ? course.bumps : [] {
            for back in [0.4,1.3] {
                for k in -6..<6 {
                    let x = Double(k)*0.14
                    func spot(_ d: Double, _ x: Double) -> MountainPoint { frame(d).lane(x)+vertical*0.03 }
                    let d = bump.distance-back
                    dye.quad(spot(d,x),spot(d,x+0.14),spot(d+0.35,x+0.14),spot(d+0.35,x))
                }
            }
            for side in [-1.0,1.0] {
                let foot = frame(bump.distance).lane(side*0.88)
                orange.beam(foot,foot+vertical*1.3,0.04)
            }
        }
        // Filets de sécurité dans les murs et à l'extérieur des lacets.
        for i in stride(from: 3,to: course.powder ? 3 : count-3,by: 2) {
            let a = frames[i-1], b = frames[i+1], ahead = frames[i+3].center-frames[i-3].center
            let fall = -ahead.y/max(0.1,hypot(ahead.x,ahead.z))
            let bend = simd_cross(frames[i-3].right,frames[i+3].right).y
            for side in [-1.0,1.0] where fall > 0.42 || abs(bend) > 0.16 && Float(side)*bend > 0 {
                let p = a.lane(side*1.19)+vertical*0.1, q = b.lane(side*1.19)+vertical*0.1
                let before = nets.positions.count
                nets.quad(p,q,q+vertical*1.75,p+vertical*1.75)
                if nets.positions.count == before+6 {
                    let w = Double(simd_distance(p,q))
                    nets.uv += [CGPoint(x:0,y:1.75),CGPoint(x:w,y:1.75),CGPoint(x:w,y:0),
                                CGPoint(x:0,y:1.75),CGPoint(x:w,y:0),CGPoint(x:0,y:0)]
                } else {
                    nets.positions.removeLast(nets.positions.count-before)
                    nets.normals.removeLast(nets.normals.count-before)
                }
                red.beam(p-vertical*0.3,p+vertical*1.85,0.022)
            }
        }
        for n in 0..<Int(ceil(length/20)) {
            let f = frame(Double(n)*20)
            for side in [-1.0,1.0] {
                let foot = f.lane(side*1.105)
                let height: Float = side > 0 && n.isMultiple(of: 5) ? 2.65 : 2.05
                markers.beam(foot,foot+vertical*height,0.055)
                if side > 0 { orange.beam(foot+vertical*height,foot+vertical*(height+0.38),0.057) }
            }
        }
        for (i,gate) in course.gates.enumerated() where !gate.open {
            let f = frame(gate.distance)
            for side in [-1.0,1.0] {
                let foot = f.lane(gate.offset+side*gate.half)
                let flag = f.right*Float(side*SkiCourse.Gate.panel)
                // Slalom : piquets seuls, sans fanion.
                if course.event == .slalom {
                    if i.isMultiple(of: 2) { red.beam(foot,foot+vertical*1.85,0.032) }
                    else { blue.beam(foot,foot+vertical*1.85,0.032) }
                    raceWhite.beam(foot+vertical*1.5,foot+vertical*1.58,0.036)
                    continue
                }
                for p in [foot,foot+flag] {
                    if i.isMultiple(of: 2) { red.beam(p,p+vertical*1.83,0.035) }
                    else { blue.beam(p,p+vertical*1.83,0.035) }
                }
                let top = foot+vertical*1.59, bottom = foot+vertical
                let wind = simd_cross(vertical,f.right)
                func fold(_ t: Float) -> MountainPoint {
                    let bow = sin(t * .pi)
                    return flag*t + wind*(bow*(0.092+0.026*sin(14*t)))-vertical*(bow*0.025)
                }
                for k in 0..<8 {
                    let a = fold(Float(k)/8), b = fold(Float(k+1)/8)
                    let lip = top+vertical*0.055
                    raceWhite.quad(top+a,top+b,lip+b,lip+a)
                    if i.isMultiple(of:2) { red.quad(top+a,top+b,bottom+b,bottom+a) }
                    else { blue.quad(top+a,top+b,bottom+b,bottom+a) }
                }
                for post in [foot,foot+flag] {
                    raceWhite.beam(post+vertical*0.72,post+vertical*0.83,0.039)
                }

            }
        }
        // Position et type des lignes issus du plan du domaine. Pylônes,
        // véhicules et gares sont illustratifs, pas un inventaire technique.
        let origin = course.track[0]
        let scale = cos(origin.lat * .pi / 180)*111320
        let ground = Ground(height: { x,z in
            dem.height(Double(x),Double(z)) == nil ? nil : surface(x,z,axis(x,z))
        },axis: { x,z in
            guard let near = axis(x,z) else { return nil }
            let c = road[key(x,z)]!.min { simd_distance_squared(SIMD2(full[$0].center.x,full[$0].center.z),SIMD2(x,z)) <
                simd_distance_squared(SIMD2(full[$1].center.x,full[$1].center.z),SIMD2(x,z)) }!
            return (near.distance,full[c].center,full[c].right)
        })
        let lines = lifts.map { lift in
            (name: lift.n,kind: LiftKind(lift.t),look: LiftLook(facts[lift.liftKey],kind: LiftKind(lift.t),length: Double(lift.mapLength)),path: lift.coordinates.map {
                MountainPoint(Float(($0.longitude-origin.lon)*scale),0,Float((origin.lat-$0.latitude)*110540))
            })
        }
        let starts = install(lines,ground: ground,low: [xs.min()!-500,0,zs.min()!-500],high: [xs.max()!+500,0,zs.max()!+500])
        let near = starts.filter { hypot($0.x-finish.center.x,$0.z-finish.center.z) < 260 }
        // Les vrais bâtiments disent si l'arrivée est au village.
        let houses = buildings.values.joined().filter { hypot($0.x-finish.center.x,$0.z-finish.center.z) < 260 }.count
        place = houses >= 5 ? .front : FinishPlace(starts: near.count)
        let tail = Array(full.suffix(12))
        self.finish(place,line: finish,runout: full.count > ribbon.count ? [finish]+tail : [],
                    approach: Array(frames.suffix(min(frames.count,10)).dropLast()),ground: ground,stations: starts,
                    built: !real.isEmpty || dem.surveyed(Double(finish.center.x),Double(finish.center.z)))
    }

    /// Montagnes autour de la grille fine, jusqu'à 25 km. Le maillage rayonne depuis
    /// la piste : sa finesse à l'écran reste constante, du versant d'en face à l'horizon.
    mutating func panorama(_ dem: SkiTerrain, base: Double, low: SIMD2<Float>, high: SIMD2<Float>, soil: inout [MountainPoint: SIMD4<Float>],
                           sectors: Int = 960) {
        let middle = (low+high)/2, half = (high-low)/2, far: Float = 25000
        let rings = Int(log(far/min(half.x,half.y))/0.022*Float(sectors)/960)
        var inner = [MountainPoint?]()
        for k in -1...rings {
            if Task.isCancelled { return }
            var ring = [MountainPoint?]()
            ring.reserveCapacity(sectors)
            for s in 0..<sectors {
                let angle = Float(s)/Float(sectors)*2 * .pi, way = SIMD2(cos(angle),sin(angle))
                // Bord de la grille fine dans cette direction.
                let edge = min(half.x/max(0.0001,abs(way.x)),half.y/max(0.0001,abs(way.y)))
                let t = Float(max(0,k))/Float(rings), range = k < 0 ? edge*0.97 : edge*pow(far/edge,t)
                func rise(_ r: Float) -> Float? {
                    let at = middle+way*r
                    return dem.height(Double(at.x),Double(at.y)).map { Float($0-base) }
                }
                guard var y = rise(range) else { ring.append(nil); continue }
                // Au loin, garder les crêtes qui passent entre deux anneaux.
                let gap = range*log(far/edge)/Float(rings)
                if k > 0, gap > 60 { y = max(y,rise(range-gap/3) ?? y,rise(range+gap/3) ?? y) }
                // Le premier anneau passe sous la grille, sans fente au raccord.
                y -= k < 0 ? 12 : k == 0 ? 0.6 : 0
                // Rondeur de la Terre, réfraction comprise.
                y -= range*range/14_600_000
                let at = middle+way*range, p = MountainPoint(at.x,y,at.y)
                soil[p] = dem.land(Double(at.x),Double(at.y)) ?? .zero
                ring.append(p)
            }
            if !inner.isEmpty {
                for s in 0..<sectors {
                    let next = (s+1)%sectors
                    if let a = inner[s], let b = inner[next], let c = ring[next], let d = ring[s] { terrain.quad(a,b,c,d) }
                }
            }
            inner = ring
        }
    }

    /// Grands ensembles géologiques : dolomie pâle, calcaire gris clair des Préalpes,
    /// du Jura et des Alpes du Nord, roche sombre ailleurs.
    static func rock(_ lat: Double, _ lon: Double) -> MountainPoint {
        let dolomites = (46.0...46.95).contains(lat) && (11.45...12.7).contains(lon) || (46.05...46.35).contains(lat) && (10.8...11).contains(lon)
        if dolomites { return [0.50,0.44,0.40] }
        let prealps = (45.9...46.45).contains(lat) && lon < 6.78 || (45.35...45.9).contains(lat) && lon < 6.33 ||
            (44.55...45.35).contains(lat) && lon < 5.78 || (46.45...48).contains(lat) && lon < 7.1
        let north = lat > 46.52 && lat < 47.2 && (7.1...9.6).contains(lon) || lat > 47.22 && lat < 48.2 && (9.6...16).contains(lon)
        let pyrenees = (42.5...42.85).contains(lat) && (-0.7...0.15).contains(lon)
        return prealps || north || pyrenees ? [0.40,0.40,0.42] : [0.23,0.27,0.35]
    }

    mutating func chalet(_ ground: MountainPoint, _ size: MountainPoint, _ height: Float, detailed: Bool = false) {
        let up = MountainPoint(0,1,0)
        let x = MountainPoint(cos(size.z),0,sin(size.z)) * (size.x/2)
        let z = MountainPoint(-sin(size.z),0,cos(size.z)) * (size.y/2)
        let eave = ground+up*max(3,height)
        let peak = eave+up*min(4,size.y*0.25)
        let drop = up*(height+8)
        if detailed || simd_length(ground) < 2800 {
            let chimney = peak+x*0.46+z*0.27
            timber.beam(chimney-up*2,chimney+up*0.75,0.39)
            roofs.beam(chimney+up*0.75,chimney+up*0.93,0.49)
        }
        for sign: Float in [-1,1] {
            let a = eave+(x+z)*sign, b = eave+(x-z)*sign, c = eave-(x+z)*sign
            timber.quad(a,b,b-drop,a-drop)
            timber.quad(b,c,c-drop,b-drop)
            timber.triangle(a,peak+x*sign,b)
            let overhang = z*sign*1.12-up*0.18
            let gable = x*sign*1.09
            roofs.quad(eave+gable+overhang,peak+gable,peak-gable,eave-gable+overhang)
            eaves.quad(eave+gable+overhang,eave-gable+overhang,
                       eave-gable+overhang-up*0.36,eave+gable+overhang-up*0.36)
            if detailed || simd_length(ground) < 2800 {
                for j in -1...1 {
                    let center = eave+z*sign*1.012+x*(Float(j)*0.54)-up*1.65
                    let w = x*min(0.13,0.78/simd_length(x))
                    windows.quad(center-w,center+w,center+w-up*1.42,center-w-up*1.42)
                }
            }
        }
    }
}
