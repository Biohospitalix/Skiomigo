import Foundation

// Résultats du code iPhone, à comparer avec le portage Android. Lancé depuis la racine du dépôt.
struct Run: Encodable { let name: String, key: String, length: Double, events: [String], points: [[Double]], named: Bool, difficulty: String, profiled: Bool, powder: Bool, bumps: [Double] }
struct Time: Encodable { let run: Int, event: String, style: String, limit: Double, time: Double, points: Int, falls: Int, jumps: Int, top: Double, gates: [Double], lane: [Double] }
struct Ground: Encodable { let wide: [Double], lat: Double, lon: Double, samples: [Double], forest: [Bool], centers: [Float], run: Int, sun: [Float], houses: [Float] }
struct Out: Encodable { var catalogue = [String: [String]](), selection = [String: [Int]](), runs = [Run](), times = [Time](), grounds = [Ground](), music = [Float](), snow = [Float]() }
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
        out.runs.append(Run(name: entry.name,key: c.recordKey,length: c.length,events: c.events.map(\.rawValue),
                            points: c.track.map { [$0.lat,$0.lon,$0.alt] },named: true,difficulty: entry.difficulty.rawValue,profiled: c.profiled,powder: c.powder,bumps: c.bumps.flatMap { [$0.distance,$0.before,$0.after] }))
        for event in c.events {
            let staged = c.staged(event)
            for style in SkiStyle.allCases {
                let limit = style == .alpine ? 17.0 : 24
                var round = SkiRound(), lanes = [Double](), step = 0
                round.avatar = style
                round.playing = true
                while round.playing {
                    round.pilot(staged,limit: limit)
                    round.advance(1.0/30,course: staged)
                    if step % 30 == 0 { lanes.append(round.lane) }
                    step += 1
                }
                out.times.append(Time(run: index,event: event.rawValue,style: style.rawValue,limit: limit,time: round.total,points: round.points,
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
                out.times.append(Time(run: index,event: event.rawValue,style: mode.rawValue,limit: 0,time: hand.total,points: hand.points,falls: hand.falls,jumps: hand.jumps,top: hand.top,gates: [],lane: lanes))
            }
            let reference = SkiMedal.reference(for: staged)
            out.times.append(Time(run: index,event: event.rawValue,style: "reference",limit: 0,time: reference.time,points: reference.points,falls: 0,jumps: 0,top: 0,gates: [],lane: []))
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
for i in 0..<44100 { let v = voice.next(mix); if i % 441 == 0 { out.snow.append(v) } }
FileHandle.standardOutput.write(try! JSONEncoder().encode(out))
