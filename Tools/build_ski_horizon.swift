// Montagnes et forêts visibles depuis les pistes du jeu, pour reconnaître le
// paysage : relief au pas d'environ 27 m jusqu'à 1,8 km, 54 m jusqu'à 4 km, 108 m
// jusqu'à 12 km et 216 m jusqu'à 26 km (valeurs dans les Alpes), avec la part de
// forêt, les lacs, les villes et les glaciers.
//
// Usage, à la racine du projet : horizon TRACÉS.json CACHE [EUROPE-DEM]
// TRACÉS.json : [{"c": [lat, lon, ...], "main": true}, ...], toutes les pistes
// nommées. « main » marque celles que le jeu propose, entourées plus largement.
// EUROPE-DEM : sortie complète de build_europe_dem.py. Ses blocs couverts par une
// grille aussi fine d'ici sont retirés de Skiomigo/europe-dem.bin.
// Écrit Skiomigo/horizon.bin, au format SKI1, tuiles Web Mercator de 256 points
// de niveau 9 à 12, comprimées en LZMA. Une tuile contient l'écart de chaque point à une prédiction
// plane (octets faibles, puis octets forts), puis, à quatre points par octet, la part de
// forêt de 0 à 3 et le sol (1 eau, 2 ville, 3 glacier).
// SkiTerrain.swift fait le calcul inverse et connaît le pas d'altitude.
import CoreGraphics
import Foundation
import ImageIO

struct Run: Decodable { let c: [Double]; var main: Bool? }
struct Key: Hashable { let z, x, y: Int }
let runs = try JSONDecoder().decode([Run].self,from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let cache = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: cache,withIntermediateDirectories: true)
let levels = [(z: 12,reach: 1800.0,narrow: 700.0,step: 1.0),(z: 11,reach: 4000.0,narrow: 2600.0,step: 3.0),(z: 10,reach: 11000.0,narrow: 8000.0,step: 6.0),(z: 9,reach: 25000.0,narrow: 20000.0,step: 16.0)]

// Blocs de 16 points utiles, par tuile.
var blocks = [Key: Set<Int>]()
for level in levels {
    let n = Double(16 << level.z)
    var marked = Set<SIMD2<Int>>()
    // Les pistes proposées d'abord : un bloc déjà vu ne se réétudie pas.
    for wide in [true,false] { var seen = Set<SIMD2<Int>>(); for run in runs where (run.main ?? true) == wide {
        for k in stride(from: 0,to: run.c.count-1,by: 2) {
            let lat = run.c[k] * .pi/180
            let x = (run.c[k+1]+180)/360*n, y = (1-asinh(tan(lat)) / .pi)/2*n
            guard seen.insert([Int(x),Int(y)]).inserted else { continue }
            let radius = (wide ? level.reach : level.narrow)/(40075017*cos(lat))*n, q = Int(radius)+1
            for i in -q...q { for j in -q...q where Double(i*i+j*j) <= (radius+0.7)*(radius+0.7) { marked.insert([Int(x)+i,Int(y)+j]) } }
        }
    } }
    for b in marked { blocks[Key(z: level.z,x: b.x >> 4,y: b.y >> 4),default: []].insert((b.y & 15)*16+(b.x & 15)) }
    print("niveau",level.z,marked.count,"blocs")
}
let keys = blocks.keys.sorted { ($0.z,$0.x,$0.y) < ($1.z,$1.x,$1.y) }
print(keys.count,"tuiles")

let setup = URLSessionConfiguration.ephemeral
setup.httpMaximumConnectionsPerHost = 8; setup.timeoutIntervalForRequest = 60
let session = URLSession(configuration: setup)
/// Garde la réponse en cache. Un fichier vide signale une tuile absente.
func fetch(_ url: String, _ name: String, _ part: Range<Int>? = nil) async -> Data? {
    let path = cache.appendingPathComponent(name)
    if let held = try? Data(contentsOf: path) { return held.isEmpty ? nil : held }
    var request = URLRequest(url: URL(string: url)!)
    if let part { request.setValue("bytes=\(part.lowerBound)-\(part.upperBound-1)",forHTTPHeaderField: "Range") }
    for attempt in 0..<4 {
        if let (data,response) = try? await session.data(for: request) {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200 || code == 206 { try? data.write(to: path); return data }
            if code == 404 || code == 204 { try? Data().write(to: path); return nil }
        }
        try? await Task.sleep(for: .seconds(1 << attempt))
    }
    print("échec",name)
    return nil
}
func all<T: Sendable>(_ list: [T], _ work: @escaping @Sendable (T) async -> Void) async {
    await withTaskGroup(of: Void.self) { group in
        var queue = list[...]
        for _ in 0..<8 { if let next = queue.popFirst() { group.addTask { await work(next) } } }
        while await group.next() != nil { if let next = queue.popFirst() { group.addTask { await work(next) } } }
    }
}

// Une tuile Mapterhorn de 512 points de niveau n vaut quatre tuiles de 256 de niveau n+1.
let sources = Array(Set(keys.map { Key(z: $0.z-1,x: $0.x >> 1,y: $0.y >> 1) }))
print("Mapterhorn",sources.count,"tuiles")
await all(sources) { _ = await fetch("https://tiles.mapterhorn.com/\($0.z)/\($0.x)/\($0.y).webp","m-\($0.z)-\($0.x)-\($0.y)") }

func longitude(_ x: Double, _ z: Int) -> Double { x/Double(256 << z)*360-180 }
func latitude(_ y: Double, _ z: Int) -> Double { atan(sinh(.pi*(1-2*y/Double(256 << z))))*180 / .pi }

// ESA WorldCover 2021, aperçu à 40 m : feuilles de 3°, 9000 points en blocs de 1024.
struct Sheet { let url: String, offsets, sizes: [Int] }
let side = 9000, perDegree = 3000.0
func place(_ lat: Double, _ lon: Double) -> (row: Int, col: Int) { (Int((90-lat)*perDegree),Int((lon+180)*perDegree)) }
var cells = Set<SIMD4<Int>>()
for key in keys {
    let a = place(latitude(Double(key.y*256),key.z),longitude(Double(key.x*256),key.z))
    let b = place(latitude(Double(key.y*256+256),key.z),longitude(Double(key.x*256+256),key.z))
    for r in Set((a.row...b.row).map { SIMD2($0/side,$0%side/1024) }) {
        for c in Set((a.col...b.col).map { SIMD2($0/side,$0%side/1024) }) { cells.insert([r.x,c.x,r.y,c.y]) }
    }
}
var sheets = [SIMD2<Int>: Sheet]()
for s in Set(cells.map { SIMD2($0.x,$0.y) }) {
    let lat = 87-3*s.x, lon = 3*s.y-180
    let name = String(format: "%@%02d%@%03d",lat < 0 ? "S" : "N",abs(lat),lon < 0 ? "W" : "E",abs(lon))
    let url = "https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/ESA_WorldCover_10m_2021_v200_\(name)_Map.tif"
    guard let head = await fetch(url,"wh-\(name)",0..<65536).map({ [UInt8]($0) }) else { continue }
    func int(_ i: Int, _ n: Int = 4) -> Int { (0..<n).reduce(0) { $0+Int(head[i+$1]) << (8*$1) } }
    var at = int(4)
    while at > 0 {
        let count = int(at,2)
        var tags = [Int: (count: Int,value: Int)]()
        for i in 0..<count { tags[int(at+2+12*i,2)] = (int(at+6+12*i),int(at+10+12*i)) }
        if tags[256]?.value == side {
            let o = tags[324]!, l = tags[325]!
            sheets[s] = Sheet(url: url,offsets: (0..<o.count).map { int(o.value+4*$0) },sizes: (0..<l.count).map { int(l.value+4*$0) })
        }
        at = int(at+2+12*count)
    }
}
let wanted = cells.filter { sheets[[$0.x,$0.y]] != nil }, index = sheets
print("WorldCover",sheets.count,"feuilles,",wanted.count,"blocs")
await all(Array(wanted)) { c in
    let sheet = index[[c.x,c.y]]!, i = c.z*9+c.w
    if sheet.sizes[i] > 0 { _ = await fetch(sheet.url,"wb-\(c.x)-\(c.y)-\(c.z)-\(c.w)",sheet.offsets[i]..<sheet.offsets[i]+sheet.sizes[i]) }
}
var cover = [SIMD4<Int>: [UInt8]]()
for c in wanted {
    guard let raw = try? Data(contentsOf: cache.appendingPathComponent("wb-\(c.x)-\(c.y)-\(c.z)-\(c.w)")), raw.count > 6,
          let flat = try? (raw.dropFirst(2).dropLast(4) as NSData).decompressed(using: .zlib) as Data else { continue }
    cover[c] = [UInt8](flat)
}
let woods = cover
func land(_ lat: Double, _ lon: Double) -> UInt8 {
    let p = place(lat,lon)
    guard let cell = woods[[p.row/side,p.col/side,p.row%side/1024,p.col%side/1024]] else { return 0 }
    return cell[(p.row%side%1024)*1024+p.col%side%1024]
}

var packed = [Data?](repeating: nil,count: keys.count)
let gate = NSLock(), masks = blocks
DispatchQueue.concurrentPerform(iterations: keys.count) { n in
    let key = keys[n], mask = masks[key]!, step = levels.first { $0.z == key.z }!.step
    guard let source = CGImageSourceCreateWithURL(cache.appendingPathComponent("m-\(key.z-1)-\(key.x >> 1)-\(key.y >> 1)") as CFURL,nil),
          let image = CGImageSourceCreateImageAtIndex(source,0,nil), image.width == 512, image.height == 512,
          let data = image.dataProvider?.data as Data? else { return }
    let size = image.bitsPerPixel/8, row = image.bytesPerRow
    var grid = [Int](repeating: 0,count: 65536), forest = [UInt8](repeating: 0,count: 16384), ground = forest
    data.withUnsafeBytes { b in
        for i in grid.indices where mask.contains((i >> 12)*16+((i & 255) >> 4)) {
            let o = ((key.y & 1)*256+(i >> 8))*row+((key.x & 1)*256+(i & 255))*size
            let h = Double(b[o])*256+Double(b[o+1])+Double(b[o+2])/256-32768
            grid[i] = max(1,min(8000,Int((h/step).rounded())))
            var sum = 0, water = 0, town = 0, ice = 0
            for v in 0..<3 { for u in 0..<3 {
                let kind = land(latitude(Double(key.y*256+(i >> 8))+(Double(v)+0.5)/3,key.z),longitude(Double(key.x*256+(i & 255))+(Double(u)+0.5)/3,key.z))
                sum += kind == 10 ? 1 : 0; water += kind == 80 ? 1 : 0; town += kind == 50 ? 1 : 0; ice += kind == 70 ? 1 : 0
            } }
            ground[i >> 2] |= (water > 4 ? 1 : ice > 4 ? 3 : town > 3 ? 2 : 0) << UInt8(2*(i & 3))
            forest[i >> 2] |= UInt8((sum+1)/3) << (2*(i & 3))
        }
    }
    var out = [UInt8](repeating: 0,count: 131072)
    for i in grid.indices {
        let left = i & 255 > 0 ? grid[i-1] : 0, up = i > 255 ? grid[i-256] : 0, corner = i & 255 > 0 && i > 255 ? grid[i-257] : 0
        let d = Int16(truncatingIfNeeded: grid[i]-(left+up-corner)), z = UInt16(bitPattern: (d << 1) ^ (d >> 15))
        out[i] = UInt8(z & 255); out[65536+i] = UInt8(z >> 8)
    }
    guard let small = try? (Data(out+forest+ground) as NSData).compressed(using: .lzma) as Data else { return }
    gate.lock(); packed[n] = small; gate.unlock()
}
var out = Data("SKI1".utf8)
for (key,data) in zip(keys,packed) {
    guard let data else { continue }
    for v in [key.z,key.x,key.y,data.count & 65535,data.count >> 16] { out.append(UInt8(v & 255)); out.append(UInt8(v >> 8)) }
    out.append(data)
}
try out.write(to: URL(fileURLWithPath: "Skiomigo/horizon.bin"))
var weight = [Int: Int]()
for (key,data) in zip(keys,packed) { weight[key.z,default: 0] += data?.count ?? 0 }
print(weight)
print("horizon.bin",packed.count { $0 != nil },"/",keys.count,"tuiles",out.count,"octets")

// Ne garder de l'ancien relief européen que ce que celui-ci ne couvre pas.
if CommandLine.arguments.count > 3 {
    let old = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
    var slim = Data("SKI1".utf8), i = 4, kept = 0
    func word(_ i: Int) -> Int { Int(old[i])+256*Int(old[i+1]) }
    while i+10 <= old.count {
        let key = Key(z: word(i),x: word(i+2),y: word(i+4)), size = word(i+6)+65536*word(i+8), next = i+10+size
        defer { i = next }
        guard let raw = try? (old.subdata(in: i+10..<next) as NSData).decompressed(using: .zlib) as Data else { continue }
        var grid = raw.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        for k in grid.indices where k & 255 != 0 { grid[k] = grid[k] &+ grid[k-1] }
        // Niveau 12 : comparé au niveau 11, dont un bloc couvre deux blocs fins.
        let deep = min(key.z,11), shift = key.z-deep
        var used = false
        for b in 0..<256 {
            let x = (key.x*16+(b & 15)) >> shift, y = (key.y*16+(b >> 4)) >> shift
            // Un bloc voisin manquant laisserait un trou au bord.
            let covered = (-1...1).allSatisfy { u in (-1...1).allSatisfy { v in
                blocks[Key(z: deep,x: (x+u) >> 4,y: (y+v) >> 4)]?.contains(((y+v) & 15)*16+((x+u) & 15)) == true
            } }
            for r in 0..<16 { for c in 0..<16 {
                let k = ((b >> 4)*16+r)*256+(b & 15)*16+c
                if covered { grid[k] = 0 } else if grid[k] > 0 { used = true }
            } }
        }
        guard used else { continue }
        for k in grid.indices.reversed() where k & 255 != 0 { grid[k] = grid[k] &- grid[k-1] }
        let small = try (grid.withUnsafeBytes { Data($0) } as NSData).compressed(using: .zlib) as Data
        for v in [key.z,key.x,key.y,small.count & 65535,small.count >> 16] { slim.append(UInt8(v & 255)); slim.append(UInt8(v >> 8)) }
        slim.append(small); kept += 1
    }
    try slim.write(to: URL(fileURLWithPath: "Skiomigo/europe-dem.bin"))
    print("europe-dem.bin",kept,"tuiles",slim.count,"octets")
}
