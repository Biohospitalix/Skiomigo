import Compression
import Foundation

/// Tuiles locales IGN et Mapzen. Décodage à la demande, limité à la partie en cours.
final class SkiTerrain {
    private struct Key: Hashable {
        let zoom, x, y: Int
    }
    private struct Archive {
        let data: Data
        var ranges = [Key: Range<Int>]()
        init(_ file: String) {
            #if os(macOS)
            let resource: URL? = URL(fileURLWithPath: "Skiomigo/\(file).bin")
            #else
            let resource = Bundle.main.url(forResource: file, withExtension: "bin")
            #endif
            guard let url = resource,
                  let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
                  bytes.prefix(4) == Data("SKI1".utf8) else { data = Data(); return }
            data = bytes
            var i = 4
            func word(_ i: Int) -> Int { Int(bytes[i]) + 256*Int(bytes[i+1]) }
            while i+10 <= bytes.count {
                let key = Key(zoom: word(i), x: word(i+2), y: word(i+4))
                let size = word(i+6) + 65536*word(i+8)
                i += 10
                guard i+size <= bytes.count else { break }
                ranges[key] = i..<(i+size)
                i += size
            }
        }
        /// Contenu de taille variable, jusqu'à `most` octets.
        func unpack(_ key: Key, most: Int) -> [UInt8]? {
            guard let range = ranges[key] else { return nil }
            var output = [UInt8](repeating: 0, count: most)
            let count = data.withUnsafeBytes { bytes in
                compression_decode_buffer(&output, most, bytes.bindMemory(to: UInt8.self).baseAddress! + range.lowerBound,
                                          range.count, nil, COMPRESSION_ZLIB)
            }
            return Array(output.prefix(count))
        }
        func unpack(_ key: Key, size: Int, _ method: compression_algorithm = COMPRESSION_ZLIB) -> [UInt8]? {
            guard let range = ranges[key] else { return nil }
            var output = [UInt8](repeating: 0, count: size)
            let count = data.withUnsafeBytes { bytes in
                compression_decode_buffer(&output, size, bytes.bindMemory(to: UInt8.self).baseAddress! + range.lowerBound,
                                          range.count, nil, method)
            }
            return count == size ? output : nil
        }
    }

    private static let archive = Archive("mountains")
    private static let european = Archive("europe-dem")
    /// Vrais arbres et vrais bâtiments autour des pistes du jeu. Voir
    /// Tools/build_ski_scenery.py.
    private static let woods = Archive("forests")
    private static let houses = Archive("buildings")
    /// Terrain fin autour des pistes. Voir Tools/build_ski_ground.swift.
    private static let ground = Archive("ground")
    /// Montagnes et part de forêt jusqu'à 26 km. Voir Tools/build_ski_horizon.swift.
    private static let horizon = Archive("horizon")
    private var missing = Set<Key>()
    private var lastMask = false
    private var heights = [Key: [Int16]]()
    private var covers = [Key: [UInt8]]()
    private var masks = [Key: [UInt8]]()
    // Dernière tuile lue par niveau : les points voisins évitent le dictionnaire.
    private var recent = [(key: Key,grid: [Int16])](repeating: (Key(zoom: -1,x: 0,y: 0),[]),count: Level.allCases.count)
    private let latitude, longitude, scale: Double

    init(_ start: TrackPoint) {
        latitude = start.lat
        longitude = start.lon
        scale = 111320 * cos(start.lat * .pi / 180)
    }

    /// Grilles d'altitude, de la plus fidèle à la plus large.
    private enum Level: Int, CaseIterable {
        case ground, ign13, h12, h11, ign10, h10, mapzen12, mapzen11, h9, mapzen9
        static let all = Level.allCases, general = all.filter { $0 != .ground }

        var zoom: Int {
            switch self {
            case .ground, .ign13: 13
            case .h12, .mapzen12: 12
            case .h11, .mapzen11: 11
            case .h10, .ign10: 10
            case .h9, .mapzen9: 9
            }
        }
        /// Grille géographique de l'IGN. Les autres sont en Web Mercator.
        var geographic: Bool { self == .ign13 || self == .ign10 }
        var panorama: Bool { self == .h12 || self == .h11 || self == .h10 || self == .h9 }
        /// Valeur d'une unité, en mètres.
        var step: Double {
            switch self {
            case .ground, .ign13, .ign10: 0.5
            case .h11: 3
            case .h10: 6
            case .h9: 16
            default: 1
            }
        }
    }

    private func load(_ level: Level, _ key: Key) -> [Int16]? {
        if let grid = heights[key] { return grid }
        if missing.contains(key) { return nil }
        // Les niveaux d'archives différentes ne partagent pas la même clé.
        let tile = Key(zoom: level.zoom,x: key.x,y: key.y)
        if level.panorama {
            guard let raw = Self.horizon.unpack(tile,size: 163840,COMPRESSION_LZMA) else { missing.insert(key); return nil }
            var grid = [Int16](repeating: 0,count: 65536)
            for i in 0..<65536 {
                let z = UInt16(raw[i])+256*UInt16(raw[65536+i])
                let left = i & 255 > 0 ? grid[i-1] : 0, up = i > 255 ? grid[i-256] : 0
                let corner = i & 255 > 0 && i > 255 ? grid[i-257] : 0
                grid[i] = Int16(bitPattern: (z >> 1) ^ (0 &- (z & 1))) &+ left &+ up &- corner
            }
            heights[key] = grid
            covers[key] = Array(raw[131072...])
            return grid
        }
        let source = level == .ground ? Self.ground : level.geographic ? Self.archive : Self.european
        guard let raw = source.unpack(tile,size: 131072) else { missing.insert(key); return nil }
        var grid = raw.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        for i in grid.indices where i & 255 != 0 { grid[i] = grid[i] &+ grid[i-1] }
        heights[key] = grid
        return grid
    }

    private func sample(_ level: Level, _ x: Int, _ y: Int) -> Double {
        let key = Key(zoom: 100+level.rawValue,x: x >> 8,y: y >> 8)
        if recent[level.rawValue].key != key { recent[level.rawValue] = (key,load(level,key) ?? []) }
        guard !recent[level.rawValue].grid.isEmpty else { return 0 }
        return Double(recent[level.rawValue].grid[(y & 255)*256+(x & 255)])*level.step
    }

    /// Grille générale seule, sans le terrain fin.
    func general(_ east: Double, _ south: Double) -> Double? { height(east,south,Level.general) }
    /// Vrai là où mountains.bin donne déjà un terrain fin.
    func ign(_ east: Double, _ south: Double) -> Bool { height(east,south,[.ign13]) != nil }
    func height(_ east: Double, _ south: Double) -> Double? { height(east,south,Level.all) }

    /// Pas de la grille qui répond ici, en mètres environ. Sert aux contrôles.
    func detail(_ east: Double, _ south: Double) -> Double {
        for level in Level.all where height(east,south,[level]) != nil { return 40075017*cos(latitude * .pi/180)/Double(256 << level.zoom) }
        return .infinity
    }

    private func height(_ east: Double, _ south: Double, _ levels: [Level]) -> Double? {
        let lat = latitude - south/110540, lon = longitude + east/scale
        let mercatorY = 1-asinh(tan(lat * .pi / 180)) / .pi
        for level in levels {
            let factor = Double(256 << level.zoom)/(level.geographic ? 180 : 360)
            let x = (lon+180)*factor-0.5
            let y = (level.geographic ? (90-lat) : mercatorY*180)*factor-0.5
            let u = Int(x), v = Int(y)
            let a = sample(level,u,v)
            guard a > 0 else { continue }
            let b = sample(level,u+1,v), c = sample(level,u,v+1), d = sample(level,u+1,v+1)
            guard min(b,c,d) > 0 else { continue }
            let t = x-Double(u), s = y-Double(v)
            return (a+(b-a)*t)*(1-s) + (c+(d-c)*t)*s
        }
        return nil
    }

    /// Parts de forêt, d'eau, de ville et de glacier entre 0 et 1, lissées entre
    /// les points. Nil si le sol est inconnu.
    func land(_ east: Double, _ south: Double) -> SIMD4<Float>? {
        let lat = latitude - south/110540, lon = longitude + east/scale
        let mercatorY = 1-asinh(tan(lat * .pi / 180)) / .pi
        for level in [Level.h12,.h11,.h10,.h9] {
            let factor = Double(256 << level.zoom)/360
            let x = (lon+180)*factor-0.5, y = mercatorY*180*factor-0.5, u = Int(x), v = Int(y)
            let t = Float(x-Double(u)), s = Float(y-Double(v))
            var value = SIMD4<Float>.zero, known = true
            for j in 0...1 { for i in 0...1 where known {
                guard sample(level,u+i,v+j) > 0, let cover = covers[Key(zoom: 100+level.rawValue,x: (u+i) >> 8,y: (v+j) >> 8)] else { known = false; break }
                let k = ((v+j) & 255)*256+((u+i) & 255), shift = UInt8(2*(k & 3))
                let weight = (i == 0 ? 1-t : t)*(j == 0 ? 1-s : s)
                value[0] += weight*Float((cover[k >> 2] >> shift) & 3)/3
                let kind = Int((cover[16384+(k >> 2)] >> shift) & 3)
                if kind > 0 { value[kind] += weight }
            } }
            if known { return value }
        }
        return nil
    }

    /// Bâtiment réel : position locale, longueur, largeur, angle et hauteur.
    struct Building { let east, south, length, width, turn, height: Float }

    func buildings(_ low: SIMD2<Double>, _ high: SIMD2<Double>) -> [Building] {
        func tile(_ east: Double, _ south: Double) -> (Double,Double) {
            let lat = (latitude-south/110540) * .pi/180
            return ((longitude+east/scale+180)/360*16384,(1-asinh(tan(lat)) / .pi)*8192)
        }
        let a = tile(low.x,low.y), b = tile(high.x,high.y)
        var result = [Building]()
        for x in Int(a.0)...max(Int(a.0),Int(b.0)) {
            for y in Int(a.1)...max(Int(a.1),Int(b.1)) {
                guard let raw = Self.houses.unpack(Key(zoom: 14,x: x,y: y),most: 1 << 17) else { continue }
                for i in stride(from: 0,to: raw.count-7,by: 8) {
                    let u = Double(x)+(Double(raw[i])+256*Double(raw[i+1])+0.5)/65536
                    let v = Double(y)+(Double(raw[i+2])+256*Double(raw[i+3])+0.5)/65536
                    let east = (u/16384*360-180-longitude)*scale
                    let south = (latitude-atan(sinh(.pi*(1-v/8192)))*180 / .pi)*110540
                    guard east > low.x, east < high.x, south > low.y, south < high.y else { continue }
                    result.append(Building(east: Float(east),south: Float(south),length: Float(raw[i+4])/2,width: Float(raw[i+5])/2,
                                           turn: Float(raw[i+6])/256 * .pi,height: Float(raw[i+7])/4))
                }
            }
        }
        return result
    }

    /// Vrai si la forêt réelle est connue ici. Sinon, le décor l'imagine.
    func surveyed(_ east: Double, _ south: Double) -> Bool {
        _ = forest(east,south)
        return lastMask
    }

    func forest(_ east: Double, _ south: Double) -> Bool {
        let lat = (latitude-south/110540) * .pi/180
        let x = Int((longitude+east/scale+180)*4194304/360)
        let y = Int((1-asinh(tan(lat)) / .pi)*2097152)
        let key = Key(zoom: 14, x: x>>8, y: y>>8)
        lastMask = false
        if missing.contains(key) { return false }
        if masks[key] == nil {
            guard let raw = Self.archive.unpack(key, size: 8192) ?? Self.woods.unpack(key, size: 8192) else { missing.insert(key); return false }
            masks[key] = raw
        }
        lastMask = true
        let bit = (y & 255)*256+(x & 255)
        return masks[key]![bit>>3] & (128 >> (bit & 7)) != 0
    }

    // Axe utilisé par le maillage, la caméra et les skis.
    func pisteCenters(_ course: SkiCourse, base: Double) -> [SIMD3<Float>] {
        let count = max(10,Int(ceil(course.length/3)))
        var centers = [SIMD3<Float>]()
        for i in 0...count {
            let d = Double(i)*course.length/Double(count)
            let p = course.point(at: d)
            let a = course.point(at: d-6), b = course.point(at: d+6)
            let x = (a.east+2*p.east+b.east)/4, z = -(a.north+2*p.north+b.north)/4
            let ground = height(x,z) ?? p.altitude
            // Le profil fin prime sur la grille moins précise du décor.
            // Sur les tronçons longs, conserver les ruptures de pente du relief.
            let index = OutingReplay.index(course.vertices,at:d,timestamp: { $0.distance }) ?? 0
            let next = course.vertices[min(index+1,course.vertices.count-1)]
            let gap = max(0,min(d-course.vertices[index].distance,next.distance-d))
            let trust = course.name == nil ? 0.7 : max(0,min(1,(13-gap)/10))
            // Le profil des pistes européennes est plus fin que la grille
            // du décor. Le conserver même au passage d’une limite de tuile.
            let altitude = course.profiled ? p.altitude :
                (abs(ground-p.altitude) < 15 ? ground+(p.altitude-ground)*trust : ground)
            centers.append(SIMD3<Float>(Float(x),Float(altitude-base),Float(z)))
        }
        return (0...count).map { i -> SIMD3<Float> in
            let before: SIMD3<Float> = centers[max(0,i-1)], after: SIMD3<Float> = centers[min(count,i+1)]
            let middle: SIMD3<Float> = centers[i]*Float(2)
            return (before + middle + after)/Float(4)
        }
    }
}

/// Axe du soleil en coordonnées locales IGN. X est l’est et Z le sud.
/// Deux heures stylisées d’hiver, indépendantes du sens de déplacement.
enum SkiSun {
    static func direction(azimuth: Float, elevation: Float) -> SIMD3<Float> {
        let az = azimuth * .pi / 180, el = elevation * .pi / 180
        return [sin(az)*cos(el),sin(el),-cos(az)*cos(el)]
    }

    static let morning = direction(azimuth: 146,elevation: 10)
    static let evening = direction(azimuth: 223,elevation: 7)

    // Du point sur la piste, balayer le relief vers le soleil. Les pas
    // s’allongent avec la distance et la résolution du modèle d’altitude.
    static func visibility(toward sun: SIMD3<Float>, rise: (Double,Double) -> Double?) -> Float {
        let horizontal = hypot(Double(sun.x),Double(sun.z))
        let tangent = Double(sun.y)/horizontal
        var distance = 24.0
        var horizon = -1.0
        while distance < 11000 {
            let x = distance*Double(sun.x)/horizontal
            let z = distance*Double(sun.z)/horizontal
            if let h = rise(x,z) {
                horizon = max(horizon,(h-1.6)/distance)
                if horizon > tangent+0.03 { return 0 }
            }
            distance += min(135,max(12,distance*0.095))
        }
        let u = Float(max(0,min(1,0.5+(tangent-horizon)/0.055)))
        return u*u*(3-2*u)
    }
}
