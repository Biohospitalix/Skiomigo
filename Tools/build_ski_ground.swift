// Terrain fin autour des pistes du jeu hors des cinq grands domaines, déjà
// couverts par mountains.bin : un point tous les 13 m environ jusqu'à 300 m de
// l'axe. De 140 à 300 m, il rejoint la grille générale, sans marche visible.
// Une piste qui n'est pas proposée (« main » à false) n'a qu'un couloir de 110 m.
//
// Se compile avec SkiTerrain.swift, qui donne la grille générale. Voir
// JEU_3D.md. Usage, à la racine du projet : ground TRACÉS.json CACHE
// Écrit Skiomigo/ground.bin, au format SKI1, tuiles Web Mercator de niveau 13,
// altitudes en demi-mètres.
import Compression
import CoreGraphics
import Foundation
import ImageIO

struct Run: Decodable { let c: [Double]; var main: Bool? }
struct Key: Hashable { let x, y: Int }
let runs = try JSONDecoder().decode([Run].self,from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let cache = URL(fileURLWithPath: CommandLine.arguments[2])
let world = Double(256 << 13), inner = 140.0, outer = 300.0
func pixel(_ lat: Double,_ lon: Double) -> (Double,Double) {
    ((lon+180)/360*world-0.5,(1-asinh(tan(lat * .pi/180)) / .pi)/2*world-0.5)
}

// Distance de chaque point de grille à la piste la plus proche.
var away = [Key: [Float]]()
for run in runs {
    let c = run.c, outer = run.main ?? true ? 300.0 : 110.0, wide = 300/outer
    let home = SkiTerrain(TrackPoint(time: .distantPast,lat: c[0],lon: c[1],alt: 0,speed: 0))
    if home.ign(0,0) { continue }
    for k in stride(from: 0,to: c.count-3,by: 2) {
        let meter = 40075017*cos(c[k] * .pi/180)/world, reach = Int(outer/meter)+1
        let n = max(1,Int(hypot((c[k]-c[k+2])*110540,(c[k+1]-c[k+3])*111320*cos(c[k] * .pi/180))/20))
        for i in 0...n {
            let t = Double(i)/Double(n), p = pixel(c[k]+(c[k+2]-c[k])*t,c[k+1]+(c[k+3]-c[k+1])*t)
            let u = Int(p.0.rounded()), v = Int(p.1.rounded())
            for y in v-reach...v+reach { for x in u-reach...u+reach {
                // Distance ramenée à l'échelle du grand couloir.
                let d = hypot(Double(x)-p.0,Double(y)-p.1)*meter*wide
                guard d < 300 else { continue }
                let i = (y & 255)*256+(x & 255)
                away[Key(x: x >> 8,y: y >> 8),default: [Float](repeating: .infinity,count: 65536)].withUnsafeMutableBufferPointer { $0[i] = min($0[i],Float(d)) }
            } }
        }
    }
}
let keys = away.keys.sorted { ($0.x,$0.y) < ($1.x,$1.y) }
func file(_ k: Key) -> URL { cache.appendingPathComponent("13-\(k.x)-\(k.y).webp") }
let missing = keys.filter { !FileManager.default.fileExists(atPath: file($0).path) }
print(keys.count,"tuiles, à lire",missing.count)
let setup = URLSessionConfiguration.ephemeral
setup.httpMaximumConnectionsPerHost = 8; setup.timeoutIntervalForRequest = 40
let session = URLSession(configuration: setup)
var volume = 0, absent = 0
await withTaskGroup(of: Int.self) { group in
    var queue = missing[...]
    func next() {
        guard let key = queue.popFirst() else { return }
        group.addTask {
            for attempt in 0..<4 {
                if let (data,response) = try? await session.data(from: URL(string: "https://tiles.mapterhorn.com/13/\(key.x)/\(key.y).webp")!) {
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if code == 200 { try? data.write(to: file(key)); return data.count }
                    if code == 404 { return 0 }
                }
                try? await Task.sleep(for: .seconds(1 << attempt))
            }
            return 0
        }
    }
    for _ in 0..<8 { next() }
    for await size in group { volume += size; absent += size > 0 ? 0 : 1; next() }
}
print("lu",volume/1_000_000,"Mo, absentes",absent)

/// Tuile de 512 points ramenée à 256, par moyenne de quatre.
func read(_ key: Key) -> [Double]? {
    guard let source = CGImageSourceCreateWithURL(file(key) as CFURL,nil), let image = CGImageSourceCreateImageAtIndex(source,0,nil),
          image.width == 512, image.height == 512, let data = image.dataProvider?.data as Data? else { return nil }
    let size = image.bitsPerPixel/8, row = image.bytesPerRow
    return data.withUnsafeBytes { b in (0..<65536).map { i in
        var sum = 0.0
        for j in 0..<4 {
            let o = ((i >> 8)*2+j/2)*row+((i & 255)*2+j%2)*size
            sum += Double(b[o])*256+Double(b[o+1])+Double(b[o+2])/256-32768
        }
        return sum/4
    } }
}
var packed = [Data?](repeating: nil,count: keys.count)
let gate = NSLock(), masks = away
DispatchQueue.concurrentPerform(iterations: keys.count) { n in
    let key = keys[n], mask = masks[key]!
    guard let fine = read(key) else { return }
    let lat0 = atan(sinh(.pi*(1-2*(Double(key.y)+0.5)/8192)))*180 / .pi, lon0 = (Double(key.x)+0.5)/8192*360-180
    let rough = SkiTerrain(TrackPoint(time: .distantPast,lat: lat0,lon: lon0,alt: 0,speed: 0)), scale = 111320*cos(lat0 * .pi/180)
    var grid = [Int16](repeating: 0,count: 65536)
    for i in grid.indices where mask[i] < Float(outer) {
        let lon = (Double(key.x*256+(i & 255))+0.5)/world*360-180
        let lat = atan(sinh(.pi*(1-2*(Double(key.y*256+(i >> 8))+0.5)/world)))*180 / .pi
        guard fine[i] > 0, fine[i] < 5000, let far = rough.general((lon-lon0)*scale,(lat0-lat)*110540) else { continue }
        let t = max(0,min(1,(Double(mask[i])-inner)/(outer-inner))), w = t*t*(3-2*t)
        grid[i] = Int16(((fine[i]*(1-w)+far*w)*2).rounded())
    }
    for i in grid.indices.reversed() where i & 255 != 0 { grid[i] = grid[i] &- grid[i-1] }
    let raw = grid.withUnsafeBytes { Data($0) }
    guard let small = try? (raw as NSData).compressed(using: .zlib) as Data else { return }
    gate.lock(); packed[n] = small; gate.unlock()
}
var out = Data("SKI1".utf8)
for (key,data) in zip(keys,packed) {
    guard let data else { continue }
    for v in [13,key.x,key.y,data.count & 65535,data.count >> 16] { out.append(UInt8(v & 255)); out.append(UInt8(v >> 8)) }
    out.append(data)
}
try out.write(to: URL(fileURLWithPath: "Skiomigo/ground.bin"))
print("ground.bin",packed.count { $0 != nil },"tuiles",out.count,"octets")
