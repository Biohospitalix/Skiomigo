// Relève les profils fins des pistes du jeu dans les tuiles Mapterhorn, qui
// réunissent les modèles de terrain officiels ouverts : IGN, BEV, swisstopo,
// Kartverket, Lantmäteriet, ÚGKK, ČÚZK, régions italiennes, Länder allemands.
//
// Usage : swiftc -O Tools/build_ski_relief.swift -o relief
//         relief TRACÉS.json CACHE SORTIE.json [zoom]
// TRACÉS.json : [{"c": [lat, lon, ...], "raw": true si jamais damée}, ...]. La sortie, [{"source","z"}],
// se donne à Tools/build_ski_detail.py. Les tuiles sont gardées dans CACHE.
import CoreGraphics
import Foundation
import ImageIO

struct Run: Decodable { let c: [Double]; var raw: Bool? }
struct Row: Encodable { let source: [Double], z: [Int] }
let arguments = CommandLine.arguments
let runs = try JSONDecoder().decode([Run].self,from: Data(contentsOf: URL(fileURLWithPath: arguments[1])))
let cache = URL(fileURLWithPath: arguments[2]), zoom = arguments.count > 4 ? Int(arguments[4])! : 14
/// Cassure la plus forte, en points de pente, que laisse une dameuse. Au-delà,
/// un chemin d'été ou un talus coupé par le tracé ferait un faux tremplin.
let sharpest = 0.17
let world = Double(512 << zoom)

/// Mêmes points que SkiCatalogue.detail : pas maximal de 5 m.
func samples(_ c: [Double]) -> [(Double,Double)] {
    var points = [(c[0],c[1])]
    for k in stride(from: 0,to: c.count-3,by: 2) {
        let (x,y,a,b) = (c[k],c[k+1],c[k+2],c[k+3])
        let n = Int(ceil(hypot((x-a)*110540,(y-b)*111320*cos(x * .pi/180))/5))
        for i in 0..<n { let t = Double(i+1)/Double(n); points.append((x+(a-x)*t,y+(b-y)*t)) }
    }
    return points
}
func pixel(_ lat: Double,_ lon: Double) -> (Double,Double) {
    ((lon+180)/360*world-0.5,(1-asinh(tan(lat * .pi/180)) / .pi)/2*world-0.5)
}
/// Trois lignes parallèles à 7 m : une dameuse nivelle la largeur, et le tracé
/// du plan n'est juste qu'à quelques mètres près.
func lanes(_ p: [(Double,Double)]) -> [[(Double,Double)]] {
    p.indices.map { i in
        let a = p[max(0,i-2)], b = p[min(p.count-1,i+2)], s = 111320*cos(p[i].0 * .pi/180)
        let x = (b.1-a.1)*s, y = (b.0-a.0)*110540, l = max(0.01,hypot(x,y))
        return [-7.0,0,7].map { pixel(p[i].0-x/l*$0/110540,p[i].1+y/l*$0/s) }
    }
}
struct Key: Hashable { let x: Int, y: Int }
func corners(_ p: (Double,Double)) -> [(Int,Int)] { let u = Int(p.0), v = Int(p.1); return [(u,v),(u+1,v),(u,v+1),(u+1,v+1)] }

var wanted = Set<Key>()
for run in runs { for row in lanes(samples(run.c)) { for p in row { for (u,v) in corners(p) { wanted.insert(Key(x: u >> 9,y: v >> 9)) } } } }
let missing = wanted.filter { !FileManager.default.fileExists(atPath: cache.appendingPathComponent("\(zoom)-\($0.x)-\($0.y).webp").path) }
print(runs.count,"tracés,",wanted.count,"tuiles, à lire",missing.count)
let setup = URLSessionConfiguration.ephemeral
setup.httpMaximumConnectionsPerHost = 8; setup.timeoutIntervalForRequest = 40
let session = URLSession(configuration: setup)
var volume = 0, absent = 0
await withTaskGroup(of: (Int,Bool).self) { group in
    var queue = Array(missing)[...]
    func next() {
        guard let key = queue.popFirst() else { return }
        group.addTask {
            for attempt in 0..<4 {
                if let (data,response) = try? await session.data(from: URL(string: "https://tiles.mapterhorn.com/\(zoom)/\(key.x)/\(key.y).webp")!) {
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if code == 200 { try? data.write(to: cache.appendingPathComponent("\(zoom)-\(key.x)-\(key.y).webp")); return (data.count,true) }
                    if code == 404 { return (0,false) }
                }
                try? await Task.sleep(for: .seconds(1 << attempt))
            }
            return (0,false)
        }
    }
    for _ in 0..<8 { next() }
    for await (size,ok) in group { volume += size; absent += ok ? 0 : 1; next() }
}
print("lu",volume/1_000_000,"Mo, absentes",absent)

final class Store: @unchecked Sendable {
    private var tiles = [Key: [Float]?](), lock = NSLock()
    func tile(_ key: Key) -> [Float]? {
        lock.lock(); defer { lock.unlock() }
        if let known = tiles[key] { return known }
        let grid = Self.read(key)
        if tiles.count > 400 { tiles.removeAll() }
        tiles[key] = .some(grid)
        return grid
    }
    private static func read(_ key: Key) -> [Float]? {
        let url = cache.appendingPathComponent("\(zoom)-\(key.x)-\(key.y).webp")
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil), let image = CGImageSourceCreateImageAtIndex(source,0,nil),
              image.width == 512, image.height == 512, let data = image.dataProvider?.data as Data? else { return nil }
        // Octets bruts, sans conversion de couleur.
        let pixel = image.bitsPerPixel/8, row = image.bytesPerRow
        return data.withUnsafeBytes { b in (0..<262144).map { i in
            let o = (i >> 9)*row+(i & 511)*pixel
            return Float(b[o])*256+Float(b[o+1])+Float(b[o+2])/256-32768
        } }
    }
}
let store = Store()
func height(_ p: (Double,Double)) -> Double? {
    var h = [Double]()
    for (u,v) in corners(p) {
        guard let t = store.tile(Key(x: u >> 9,y: v >> 9)) else { return nil }
        h.append(Double(t[(v & 511)*512+(u & 511)]))
    }
    guard h.min()! > -50, h.max()! < 5000 else { return nil }
    let a = p.0-floor(p.0), b = p.1-floor(p.1)
    return (h[0]+(h[1]-h[0])*a)*(1-b)+(h[2]+(h[3]-h[2])*a)*b
}
var rows = [Row?](repeating: nil,count: runs.count)
let guardRows = NSLock()
DispatchQueue.concurrentPerform(iterations: runs.count) { n in
    let points = samples(runs[n].c), raw = runs[n].raw == true, sigma = raw ? 4.0 : 8.0
    var z = [Double]()
    for row in lanes(points) {
        let h = row.compactMap(height)
        guard h.count == 3 else { return }
        z.append((h[0]+2*h[1]+h[2])/4)
    }
    // La neige et la dameuse comblent fossés et talus de chemins. Lisser la
    // distance plutôt que l'indice. Une droite reste inchangée, même au bord.
    var s = [0.0]
    for i in points.indices.dropFirst() {
        s.append(s[i-1]+hypot((points[i].0-points[i-1].0)*110540,(points[i].1-points[i-1].1)*111320*cos(points[i].0 * .pi/180)))
    }
    var soft = z.indices.map { i -> Double in
        var w = 0.0, x = 0.0, y = 0.0, xx = 0.0, xy = 0.0
        var lo = i, hi = i
        while lo > 0, s[i]-s[lo-1] < sigma*3 { lo -= 1 }
        while hi < z.count-1, s[hi+1]-s[i] < sigma*3 { hi += 1 }
        for j in lo...hi {
            let d = s[j]-s[i], k = exp(-d*d/(2*max(0.01,sigma*sigma)))
            w += k; x += k*d; y += k*z[j]; xx += k*d*d; xy += k*d*z[j]
        }
        let spread = w*xx-x*x
        return spread > 1 ? (xx*y-x*xy)/spread : y/w
    }
    // Raboter les cassures trop vives, là où elles sont, sans toucher au reste.
    func slope(_ i: Int,_ way: Int,_ reach: Double) -> Double? {
        var j = i
        while j+way >= 0, j+way < s.count, abs(s[j]-s[i]) < reach { j += way }
        return abs(s[j]-s[i]) < reach*0.7 ? nil : (soft[i]-soft[j])/(s[j]-s[i])
    }
    if !raw { for _ in 0..<400 {
        var rough = Set<Int>()
        for i in soft.indices {
            guard let a = slope(i,-1,18), let b = slope(i,1,22), abs(b-a) > sharpest else { continue }
            rough.formUnion(max(1,i-7)..<max(1,min(soft.count-1,i+8)))
        }
        if rough.isEmpty { break }
        let old = soft
        for j in rough where j < soft.count-1 && s[j+1]-s[j-1] > 0.01 {
            let t = (s[j]-s[j-1])/(s[j+1]-s[j-1])
            soft[j] = (old[j]+old[j-1]+(old[j+1]-old[j-1])*t)/2
        }
    } }
    let row = Row(source: runs[n].c,z: soft.map { Int(($0*10).rounded()) })
    guardRows.lock(); rows[n] = row; guardRows.unlock()
}
let good = rows.compactMap { $0 }
print("profils",good.count,"/",runs.count)
try JSONEncoder().encode(good).write(to: URL(fileURLWithPath: arguments[3]))
