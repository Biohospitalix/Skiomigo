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
        func unpack(_ key: Key, size: Int) -> [UInt8]? {
            guard let range = ranges[key] else { return nil }
            var output = [UInt8](repeating: 0, count: size)
            let count = data.withUnsafeBytes { bytes in
                compression_decode_buffer(&output, size, bytes.bindMemory(to: UInt8.self).baseAddress! + range.lowerBound,
                                          range.count, nil, COMPRESSION_ZLIB)
            }
            return count == size ? output : nil
        }
    }

    private static let archive = Archive("mountains")
    private static let european = Archive("europe-dem")
    private var missing = Set<Key>()
    private var heights = [Key: [Int16]]()
    private var masks = [Key: [UInt8]]()
    private let latitude, longitude, scale: Double

    init(_ start: TrackPoint) {
        latitude = start.lat
        longitude = start.lon
        scale = 111320 * cos(start.lat * .pi / 180)
    }

    private func sample(_ z: Int, _ x: Int, _ y: Int) -> Double {
        let key = Key(zoom: z, x: x>>8, y: y>>8)
        if heights[key] == nil {
            if missing.contains(key) { return 0 }
            let source = z == 13 || z == 10 ? Self.archive : Self.european
            guard let raw = source.unpack(key, size: 131072) else {
                missing.insert(key)
                return 0
            }
            var grid = raw.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
            for i in grid.indices where i & 255 != 0 { grid[i] = grid[i] &+ grid[i-1] }
            heights[key] = grid
        }
        return Double(heights[key]![(y & 255)*256+(x & 255)]) / (z == 13 || z == 10 ? 2 : 1)
    }

    func height(_ east: Double, _ south: Double) -> Double? {
        let lat = latitude - south/110540, lon = longitude + east/scale
        let mercatorY = 1-asinh(tan(lat * .pi / 180)) / .pi
        for z in [13,12,11,10,9] {
            let ign = z == 13 || z == 10
            let factor = Double(256 << z)/(ign ? 180 : 360)
            let x = (lon+180)*factor-0.5
            let y = (ign ? (90-lat) : mercatorY*180)*factor-0.5
            let u = Int(x), v = Int(y)
            let a = sample(z,u,v), b = sample(z,u+1,v), c = sample(z,u,v+1), d = sample(z,u+1,v+1)
            guard min(a,b,c,d) > 0 else { continue }
            let t = x-Double(u), s = y-Double(v)
            return (a+(b-a)*t)*(1-s) + (c+(d-c)*t)*s
        }
        return nil
    }

    func forest(_ east: Double, _ south: Double) -> Bool {
        let lat = (latitude-south/110540) * .pi/180
        let x = Int((longitude+east/scale+180)*4194304/360)
        let y = Int((1-asinh(tan(lat)) / .pi)*2097152)
        let key = Key(zoom: 14, x: x>>8, y: y>>8)
        if missing.contains(key) { return false }
        if masks[key] == nil {
            guard let raw = Self.archive.unpack(key, size: 8192) else { missing.insert(key); return false }
            masks[key] = raw
        }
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
        return (0...count).map { i in
            (centers[max(0,i-1)] + centers[i]*2 + centers[min(count,i+1)])/4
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
