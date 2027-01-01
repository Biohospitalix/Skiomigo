import Foundation
import simd

// Résultats du code iPhone, à comparer avec le portage Android. Lancé depuis la racine du dépôt.
struct Run: Encodable { let name: String, key: String, length: Double, events: [String], snows: [String], field: [Double], keys: [String], points: [[Double]], named: Bool, difficulty: String, profiled: Bool, powder: Bool, bumps: [Double] }
struct Time: Encodable { let run: Int, snow: String, event: String, style: String, limit: Double, time: Double, points: Int, falls: Int, jumps: Int, top: Double, gates: [Double], lane: [Double] }
struct Ground: Encodable { let wide: [Double], lat: Double, lon: Double, samples: [Double], forest: [Bool], centers: [Float], run: Int, sun: [Float], houses: [Float] }
struct Groomed: Encodable { let scene: String, runs: Int, near: [Float], ground: [Float], drive: [Float], marks: Int, cells: Int, swept: Double, tiles: [Int], back: [Float] }
struct Relived: Encodable { let points: [[Double]], title: String, key: String, length: Double, stretches: [String], states: [Double], highlight: Double }
struct Out: Encodable { var groomed = [Groomed](), relived = [Relived](), catalogue = [String: [String]](), selection = [String: [Int]](), runs = [Run](), times = [Time](), grounds = [Ground](), music = [Float](), snow = [Float]() }
var out = Out()
let decoder = JSONDecoder()
func read(_ name: String) -> Data { try! Data(contentsOf: URL(fileURLWithPath: "Skiomigo/"+name)) }
let reliefs = try! decoder.decode([String: [[Int?]]].self,from: read("ski-relief.json"))
for (id,_) in SkiCatalogue.featured+[("europe","")] {
    let map: ResortMap, heights: [[Int?]]
    if id == "europe" {
        // Station européenne compressée, déjà extraite par le script de test.
        map = try! decoder.decode(ResortMap.self,from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        heights = []
    } else {
        map = try! decoder.decode(ResortMap.self,from: read("Pistes/resort-"+id+".json"))
        heights = reliefs[id] ?? []
    }
    let entries = SkiCatalogue.entries(map,heights: heights)
    out.catalogue[id] = entries.map { "\($0.id) \($0.sections) \($0.estimated) \($0.course.recordKey)" }
    out.selection[id] = SkiCatalogue.main(entries).map(\.id)
    let best = entries.filter { $0.course.events.count > 1 }.sorted { ($0.course.events.count,$0.course.length) > ($1.course.events.count,$1.course.length) }
    for entry in best.prefix(2)+best.suffix(1)+entries.filter({ $0.course.powder }).prefix(1)+entries.filter({ !$0.course.bumps.isEmpty }).prefix(2) {
        let c = entry.course, index = out.runs.count
        // Chaque épreuve sur piste damée, puis chaque autre neige.
        let stages = (c.wild ? [] : c.events.map { c.staged($0,snow: .groomed) })+c.snows.filter { $0 != .groomed }.map { c.staged(.giant,snow: $0) }
        var field = [Double]()
        if let m = stages.last?.moguls {
            for i in 0..<300 {
                let h = m.height(c.length*Double(i)/299,lane: Double(i%23-11)*0.1)
                field += [h.rise,h.crest]
            }
        }
        out.runs.append(Run(name: entry.name,key: c.recordKey,length: c.length,events: c.events.map(\.rawValue),snows: c.snows.map(\.rawValue),field: field,keys: stages.map(\.recordKey),
                            points: c.track.map { [$0.lat,$0.lon,$0.alt] },named: true,difficulty: entry.difficulty.rawValue,profiled: c.profiled,powder: c.wild,bumps: c.bumps.flatMap { [$0.distance,$0.before,$0.after] }))
        for staged in stages {
            let event = staged.event, snow = staged.snow.rawValue
            for style in SkiStyle.allCases {
                let limit = style == .alpine ? 17.0 : 24
                var round = SkiRound(), lanes = [Double](), step = 0
                round.avatar = style
                round.playing = true
                while round.playing {
                    round.pilot(staged,limit: limit)
                    round.advance(1.0/30,course: staged)
                    if step % 30 == 0 { lanes += [round.lane,round.lift,round.hover,round.attitude] }
                    step += 1
                }
                out.times.append(Time(run: index,snow: snow,event: event.rawValue,style: style.rawValue,limit: limit,time: round.total,points: round.points,
                                      falls: round.falls,jumps: round.jumps,top: round.top,gates: staged.gates.flatMap { [$0.distance,$0.offset,$0.jump ?? -1] },lane: lanes))
            }
            // Les mêmes contacts dans chaque mode : tenus, doublés, glissés, relevés et oubliés.
            for (m,mode) in SkiControls.Mode.allCases.enumerated() {
                var hand = SkiRound(), fingers = SkiControls(), lanes = [Double](), lesson = SkiLesson(mode: mode), learned = 0.0
                fingers.mode = mode
                fingers.sensitivity = SkiControls.Sensitivity.allCases[m%3]
                hand.event = staged.event; hand.arcade = mode == .lanes; hand.training = m%2 == 1
                hand.playing = true
                fingers.restart()
                for i in 0..<2400 where hand.playing {
                    let t = Double(i)
                    if i%190 == 20 { fingers.began(1,x: 60+Double(i%3)*110,y: 300) }
                    if i%190 > 20 && i%190 < 110 && i%2 == 0 { fingers.moved(1,x: 180+150*sin(t*0.05),y: 300+90*sin(t*0.031)) }
                    if i%190 == 60 { fingers.began(2,x: 320,y: 310) }
                    if i%190 == 95 { fingers.ended(2) }
                    if i%190 == 110 { if i%380 < 190 { fingers.ended(1) } else { fingers.cancelled(1) } }
                    if i%190 == 130 { fingers.began(3,x: 40,y: 300); fingers.began(4,x: 340,y: 300) }
                    if i%190 == 150 { fingers.ended(3) }
                    if i%190 == 158 { fingers.ended(4) }
                    if i%190 == 170 { fingers.began(5,x: 300,y: 200); fingers.ended(5) }
                    fingers.update(1.0/60,roll: 1.2*sin(t*0.04),round: &hand)
                    hand.advance(1.0/60,course: staged)
                    lesson.watch(hand,1.0/60)
                    learned = Double(lesson.index)+lesson.progress
                    if i % 20 == 0 { lanes += [hand.lane,hand.steer,hand.skid,hand.spin,hand.flip,learned,hand.bearing,hand.sway] }
                }
                out.times.append(Time(run: index,snow: snow,event: event.rawValue,style: mode.rawValue,limit: 0,time: hand.total,points: hand.points,falls: hand.falls,jumps: hand.jumps,top: hand.top,gates: [],lane: lanes))
            }
            let reference = SkiMedal.reference(for: staged)
            out.times.append(Time(run: index,snow: snow,event: event.rawValue,style: "reference",limit: 0,time: reference.time,points: reference.points,falls: 0,jumps: 0,top: 0,gates: [],lane: []))
        }
        let dem = SkiTerrain(c.track[0])
        var samples = [Double](), forest = [Bool]()
        for i in 0..<400 {
            let x = Double(i%20-10)*613+7, z = Double(i/20-10)*587-3
            samples.append(dem.height(x,z) ?? -1)
            forest.append(dem.forest(x*0.3,z*0.3))
        }
        var wide = [Double]()
        for i in 0..<900 {
            let x = Double(i%30-15)*1671+5, z = Double(i/30-15)*1653-9
            wide.append(dem.height(x,z) ?? -1)
            let land = dem.land(x,z)
            for k in 0..<4 { wide.append(land.map { Double($0[k]) } ?? -1) }
        }
        let houses = dem.buildings([-900,-700],[900,700])
        let base = dem.height(0,0) ?? 0, centers = dem.pisteCenters(c,base: base), m = centers[centers.count/2]
        let sun = [SkiSun.morning,SkiSun.evening].map { s in
            SkiSun.visibility(toward: s) { dx,dz in dem.height(Double(m.x)+dx,Double(m.z)+dz).map { $0-base-Double(m.y) } }
        }
        out.grounds.append(Ground(wide: wide,lat: c.track[0].lat,lon: c.track[0].lon,samples: samples,forest: forest,centers: centers.flatMap { [$0.x,$0.y,$0.z] },run: index,sun: sun,houses: houses.flatMap { [$0.east,$0.south,$0.length,$0.width,$0.turn,$0.height] }))
    }
}
let music = SkiMusic.render()
out.music = stride(from: 0,to: music.count,by: 997).map { music[$0] }
var voice = SnowVoice(rate: 44100), mix = SnowVoice.Mix()
mix.wind = 0.5; mix.glide = 0.7; mix.carve = 0.6; mix.scrape = 0.2; mix.tone = 660; mix.chimes = 1; mix.thud = 0.8; mix.thuds = 1; mix.falls = 1
mix.motor = 0.6; mix.strain = 0.4
for i in 0..<44100 { let v = voice.next(mix); if i % 441 == 0 { out.snow.append(v) } }
// Dameuse : mêmes pistes, même neige, même conduite et même sauvegarde.
let domain = try! decoder.decode(ResortMap.self,from: read("Pistes/resort-775634f8f5f5b072.json")), plan = GroomPlan(domain)!
for scene in GroomScene.allCases {
    let ground = GroomGround(plan,scene), run = plan.runs.first { $0.name == "Edelweiss" && $0.length > 500 }!
    var near = [Float](), snow = [Float](), drive = [Float](), tiles = [Int]()
    for i in 0..<4000 {
        let p = plan.low+(plan.high-plan.low)*SIMD2(Float(i%63)/62,Float(i/63)/63), n = plan.nearest(p)
        near += n.map { [Float($0.run),$0.along,$0.side,$0.distance] } ?? [-1,0,0,0]
        if i%4 == 0 { snow += [ground.natural(p),ground.bench(p,n),ground.raw(p,n)] }
    }
    for d in stride(from: Float(0),to: run.length,by: 1.3) { let (c,way) = run.at(d), p = c+SIMD2(-way.y,way.x)*sin(d)*9, n = plan.nearest(p); snow += [ground.natural(p),ground.bench(p,n),ground.raw(p,n)] }
    let start = run.at(20)
    var shift = GroomShift(scene: scene,machine: Groomer(place: start.point,heading: atan2(start.way.x,-start.way.y)))
    for i in 0..<(60*75) {
        let t = Float(i)/60
        // Commandes imposées : avance, virages, excès de vitesse, fraise levée, recul et obstacle.
        shift.machine.lever = t < 30 ? 0.7 : t < 45 ? 1 : t < 52 ? 0 : t < 60 ? -0.8 : 0.6
        let m = shift.machine, axis = plan.nearest(m.place)!, line = plan.runs[axis.run], goal = line.at(min(line.length,axis.along+12)).point-m.place
        shift.machine.steer = max(-1,min(1,atan2(simd_dot(goal,m.right),simd_dot(goal,m.way))*2+0.5*sin(t*0.5)))
        shift.machine.tiller = !(t > 38 && t < 42)
        let rock = run.at(150).point
        shift.update(1.0/60,ground: ground,obstacles: [[rock.x,rock.y,1.5]])
        if i%60 == 0 { let m = shift.machine; drive += [m.place.x,m.place.y,m.heading,m.speed,m.grade,m.cross,ground.surface(m.comb,shift.field)] }
    }
    for (k,t) in shift.field.tiles.sorted(by: { ($0.key.x,$0.key.y) < ($1.key.x,$1.key.y) }) { tiles += [Int(k.x),Int(k.y),t.reduce(0) { $0+Int($1) }] }
    let back = GroomShift(shift.save)
    out.groomed.append(Groomed(scene: scene.rawValue,runs: plan.runs.count,near: near,ground: snow,drive: drive,marks: shift.marks.count,cells: shift.cells.values.reduce(0) { $0+$1.count },
                               swept: shift.swept,tiles: tiles,back: shift.marks.map { back.field.value([$0.x,$0.z]) }))
}
// Descentes revécues : vraies pistes, GPS bruité, arrêt, trou et trace trop courte.
for (n,name) in ["Edelweiss","Panoramique","Blanchons","Edelweiss","Edelweiss"].enumerated() {
    let line = domain.runs.filter { $0.n == name }.max { $0.c.count < $1.c.count }!.coordinates, east = 111320*cos(line[0].latitude * .pi/180)
    var points = [TrackPoint](), seed = UInt64(7+n), at = 0, done = 0.0, walked = 0.0, clock = 0.0, paused = 0
    func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 40)/Double(1 << 24)*2-1 }
    while at < line.count-1 && !(n == 4 && points.count > 6) {
        let a = line[at], b = line[at+1], dx = (b.longitude-a.longitude)*east, dy = (b.latitude-a.latitude)*110540, span = hypot(dx,dy)
        if done > span { done -= span; at += 1; continue }
        let way = SIMD2(dx,dy)/span, p = SIMD2((a.longitude-line[0].longitude)*east,(a.latitude-line[0].latitude)*110540)+way*done+SIMD2(way.y,-way.x)*5*sin(walked*0.075)
        let resting = walked > 400 && paused < 20, speed = resting ? 0 : 12+3*sin(walked/120)
        points.append(TrackPoint(time: Date(timeIntervalSince1970: 1_770_000_000+clock),lat: line[0].latitude+(p.y+noise()*2.5)/110540,lon: line[0].longitude+(p.x+noise()*2.5)/east,alt: 2000-walked*0.2,speed: speed))
        clock += n == 3 && points.count == 40 ? 60 : 1
        if resting { paused += 1 } else { done += speed; walked += speed }
    }
    let found = SkiRelive(points: points,run: Segment(kind: .run,start: 0,end: points.count-1,duration: clock,movingTime: clock,distance: walked,vertical: 300,maxSpeed: 15),map: domain)
    out.relived.append(Relived(points: points.map { [$0.lat,$0.lon,$0.alt,$0.speed,$0.time.timeIntervalSince1970*1000] },title: found?.title ?? "-",key: found?.course.recordKey ?? "",length: found?.course.length ?? 0,
        stretches: found?.stretches.map { "\($0.name)/\($0.difficulty.rawValue)" } ?? [],states: found.map { r in
            stride(from: 0,through: r.duration,by: 0.37).flatMap { t -> [Double] in
                let s = r.state(at: t), q = r.round(at: t,style: .alpine,playing: true)
                return [s.distance,s.lane,s.lateral,s.turning,s.speed,q.steer,q.tuck,q.grade,q.bearing]
            } } ?? [],highlight: found?.highlight(20) ?? 0))
}
FileHandle.standardOutput.write(try! JSONEncoder().encode(out))
