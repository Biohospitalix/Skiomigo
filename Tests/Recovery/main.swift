import simd
import Foundation

let fm = FileManager.default
let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: dir) }
let start = Calendar.current.startOfDay(for: .now).addingTimeInterval(3600)

func track(_ times: [Int]) -> SkiSession {
    var engine = SkiEngine()
    for i in times {
        engine.add(TrackPoint(time: start.addingTimeInterval(Double(i)), lat: 45 - Double(i)*0.00009,
                              lon: 6, alt: 2000 - Double(i), speed: 10))
    }
    return SkiSession(startDate: engine.points[0].time, source: "Apple Watch", points: engine.points,
                      segments: engine.segments, stats: engine.stats, awaitingPhone: true)
}

let gap = track([0, 1, 2, 602])
precondition(gap.stats.skiDistance == 0 && gap.stats.verticalDrop == 0 && gap.stats.totalDistance < 21)
let two = track(Array(0...40) + Array(641...681))
precondition(two.stats.runCount == 2 && two.stats.verticalDrop == 80 && two.stats.averageSpeed < 11)
print("OK GPS 600 s et reprise")
let backup = dir.appendingPathComponent("en-cours.json")
try JSONEncoder().encode(two).write(to: backup)
let file = dir.appendingPathComponent(two.id.uuidString + ".json")
try fm.createDirectory(at: file, withIntermediateDirectories: true)
let store = SessionStore(folder: dir)
precondition(store.sessions.isEmpty && store.pending?.id == two.id && fm.fileExists(atPath: backup.path))
try fm.removeItem(at: file)
precondition(store.finish(two) && !fm.fileExists(atPath: backup.path))
print("OK secours préservé et réessai")
var older = gap
older.id = two.id
try JSONEncoder().encode(older).write(to: backup)
let reloaded = SessionStore(folder: dir)
precondition(reloaded.sessions.count == 1 && reloaded.detail(two.id)?.stats.runCount == 2 && !fm.fileExists(atPath: backup.path))
precondition(reloaded.sessions[0].awaitingPhone)
reloaded.update(two.id) { $0.awaitingPhone = false }
precondition(reloaded.importFile(file) == two.id && !reloaded.sessions[0].awaitingPhone)
print("OK reprise après interruption, transfert en attente et doublon")
let inbox = SessionStore(folder: dir.appendingPathComponent("phone"))
precondition(inbox.importFile(file) == two.id && !inbox.sessions[0].awaitingPhone)
reloaded.update(two.id) { $0.savedToHealth = true }
precondition(inbox.importFile(file) == two.id && inbox.detail(two.id)?.savedToHealth == true)
precondition(inbox.sessions.count == 1)
print("OK confirmation Santé reçue après la sortie Watch")
let overlap = DayTrack(day: start, sessions: [track(Array(0...100)), track(Array(95...170))])
precondition(overlap.points.count == 171 && Set(overlap.points.map(\.time)).count == 171)
precondition(overlap.segments.allSatisfy { $0.start <= $0.end && $0.end < overlap.points.count })
precondition(overlap.segments.count == 1 && overlap.segments[0].vertical == 170)
print("OK recouvrement partiel")

func loop(_ times: ClosedRange<Int>, offset: Double, source: String) -> SkiSession {
    var engine = SkiEngine()
    for i in times {
        let height = 300 - abs(300 - i % 600)
        engine.add(TrackPoint(time: start.addingTimeInterval(Double(i)), lat: 45 + Double(height)*0.00004,
                              lon: 6, alt: 1500 + offset + Double(height), speed: 5))
    }
    return SkiSession(startDate: engine.points[0].time, source: source, points: engine.points,
                      segments: engine.segments, stats: engine.stats)
}
let phone = loop(0...600, offset: 0, source: "iPhone")
let watch = loop(0...600, offset: 45, source: "Apple Watch")
let lift = loop(0...300, offset: 0, source: "iPhone")
precondition(lift.stats.verticalDrop == 0 && lift.stats.runCount == 0 && lift.stats.skiDistance == 0)
let combined = SkiDaySummary(day: start, sessions: [phone, watch])
precondition(combined.outings == 1 && combined.runCount == 1 && combined.verticalDrop == 300)
precondition(combined.skiDistance == phone.stats.skiDistance && phone.points.first?.alt == 1500)
// Ancienne sortie unique avec un décrochage ponctuel, résumé et segments périmés.
let journalDir = dir.appendingPathComponent("journal")
let journal = SessionStore(folder: journalDir)
var legacy = phone
legacy.points[410].alt = 0
legacy.stats.verticalDrop = 13098
legacy.stats.runCount = 20
legacy.stats.duration = 570
legacy.stats.calories = 1126
legacy.segments[1].vertical = 13098
precondition(journal.save(legacy))
let originalURL = journal.url(legacy.id)
let before = try Data(contentsOf: originalURL)
let cachedURL = journalDir.appendingPathComponent("index").appendingPathComponent(legacy.id.uuidString)
var cached = try JSONSerialization.jsonObject(with: Data(contentsOf: cachedURL)) as! [String: Any]
cached.removeValue(forKey: "calculationVersion")
cached["stats"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy.stats))
try JSONSerialization.data(withJSONObject: cached).write(to: cachedURL)
let reopened = SessionStore(folder: journalDir)
let corrected = reopened.detail(legacy.id)!
precondition(corrected.stats.verticalDrop == 300 && corrected.stats.runCount == 1)
precondition(corrected.stats.duration == 570 && corrected.stats.calories == 1126)
precondition(corrected.points.count == 600 && corrected.runs[0].end == 599 && reopened.original(legacy.id)?.points == legacy.points)
precondition(corrected.runs[0].vertical == 300 && corrected.forJournal().stats == corrected.stats)
precondition(SkiDaySummary(reopened.sessions[0]).verticalDrop == 300)
precondition(DayTrack(day: start, sessions: reopened.day(start)).segments.last?.vertical == 300)
let after = try Data(contentsOf: originalURL)
precondition(before == after)
print("OK ancienne sortie unique, détail, résumé, replay et conservation du fichier original")
// Après une pause, plusieurs mesures décalées de plus de 1 km sur place.
var pausedTrip = phone
pausedTrip.points[1].alt -= 144
for i in 200...600 { pausedTrip.points[i].time += 13 }
for i in 200...202 { pausedTrip.points[i].alt += 1080 }
let cleaned = pausedTrip.forJournal()
precondition(cleaned.stats.verticalDrop == 300 && cleaned.stats.maxAltitude == 1800)
precondition(cleaned.stats.runCount == 1 && cleaned.points.count == 597)
print("OK décrochage au départ et trois mesures aberrantes après une pause")
let switched = SkiDaySummary(day: start, sessions: [
    loop(0...430, offset: 0, source: "iPhone"), loop(396...600, offset: 45, source: "Apple Watch")])
precondition(switched.runCount == 1 && switched.verticalDrop == 300)
let repeated = SkiDaySummary(day: start, sessions: [phone, loop(1200...1800, offset: 0, source: "iPhone")])
precondition(repeated.outings == 2 && repeated.runCount == 2 && repeated.verticalDrop == 600)
let filled = SkiDaySummary(day: start, sessions: [two, track(Array(200...260))])
precondition(filled.runCount == 3 && filled.verticalDrop == 140)
print("OK remontée exclue, iPhone + Watch, changement de baromètre, piste répétée et trous GPS")
reloaded.delete(reloaded.sessions[0])
reloaded.update(two.id) { $0.savedToHealth = true }
precondition(reloaded.sessions.isEmpty && reloaded.detail(two.id) == nil)
print("OK suppression pendant mise à jour")
let duplicate = dir.appendingPathComponent("retry.data")
try JSONEncoder().encode(two).write(to: duplicate)
precondition(reloaded.importFile(duplicate) == two.id && reloaded.sessions.isEmpty)
print("OK répétition du transfert après suppression")

for count in 0...200 {
    let ids = StoryTiming.selection(count)
    precondition(ids.count <= 16 && Set(ids).count == ids.count)
    if count > 0 { precondition(ids.first == 0 && ids.last == count - 1) }
    for replay in [0.0, 6.0] {
        for length in [0.1, 3.5, 6] {
            let item = min(StoryTiming.slot(ids.count), length)
            let beat = StoryTiming.beat(content: item * Double(ids.count) + replay)
            let frames = 210 + Int(replay * 30) + ids.count * Int(item * 30) + 4 * Int(beat * 30)
            precondition((900...1800).contains(frames))
        }
    }
}
print("OK durée des montages de 0 à 200 médias, avec ou sans descente")
func shot(_ seconds: Int, _ meters: Double, _ score: Int = 0, _ burst: String? = nil) -> StoryTiming.Candidate {
    .init(date: Date(timeIntervalSince1970: Double(seconds)), lat: 45 + meters / 111_000, lon: 6, score: score, burst: burst)
}
precondition(StoryTiming.automatic([]).isEmpty)
precondition(StoryTiming.automatic([shot(0, 0, 4), shot(60, 1, 8), shot(120, 2)]) == [1])
print("OK une seule photo à la pause, priorité au selfie")
precondition(StoryTiming.automatic([shot(0, 0), shot(300, 450), shot(540, 2), shot(1700, 0)]) == [0,1,3])
precondition(StoryTiming.automatic([shot(0, 0, 0, "A"), shot(2000, 500, 4, "A")]) == [1])
print("OK rafales, lieux distincts et retour ultérieur au même endroit")
let spread = StoryTiming.automatic((0..<80).map { shot(600 * $0, Double($0 * 200)) })
precondition(spread.count == 16 && spread.first == 0 && spread.last! >= 72 && spread == spread.sorted())
print("OK diversité sur la journée et limite de 16 moments")

// Les anciens fichiers sans segments sont analysés sans mutation.
let archive = SessionStore(folder: dir.appendingPathComponent("exploration"))
var historical = track(Array(0...100))
historical.startDate = Date(timeIntervalSince1970: 12345)
historical.segments = []
precondition(archive.save(historical))
let originalBytes = try Data(contentsOf: archive.url(historical.id))
let resort = Resort(id: "test", name: "Test", region: "", minLat: 44.9, maxLat: 45.1,
                    minLon: 5.9, maxLon: 6.1, runCount: 4, liftCount: 1)
func line(_ name: String, _ a: Int, _ b: Int, _ lon: Double = 6) -> Piste {
    Piste(n: name, d: "easy", t: nil, c: [45-Double(a)*0.00009, lon, 45-Double(b)*0.00009, lon])
}
let plan = ResortMap(runs: [line("A", 0, 50), line("A", 50, 100), line("B", 0, 100, 6.0002),
                            Piste(n: "C", d: "novice", t: nil, c: [44.995,5.99,44.995,6.01])],
                     lifts: [line("A", 0, 100)])
func explore(_ map: ResortMap) throws -> [Exploration.Trail] {
    try Exploration.scan(resort: resort, map: map, entries: archive.archiveEntries).trails
}
let trails = try explore(plan)
precondition(trails.count == 4 && trails.filter { $0.status != .unknown }.count == 1)
precondition(trails.first { $0.key == TrailKey("A") }?.status == .complete)
let untouched = try Data(contentsOf: archive.url(historical.id))
precondition(originalBytes == untouched)
let partialPlan = ResortMap(runs: [line("Long",0,200)], lifts: [])
let part = try explore(partialPlan)
precondition(part.first?.status == .partial)
let ambiguous = try explore(ResortMap(runs: [line("X",0,100),line("Y",0,100)], lifts: []))
precondition(ambiguous.allSatisfy { $0.status == .unknown })
let june = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 30))!
let july = Calendar.current.date(byAdding: .day, value: 1, to: june)!
precondition(!ExplorationPeriod.season.includes(june, now: july))
precondition(ExplorationPeriod.all.includes(june, now: july))
precondition(!ExplorationPeriod.today.includes(june, now: july))
print("OK exploration, ancien format, tronçons, croisement, remontée, parallèles et périodes")

archive.delete(archive.sessions[0])
let afterDelete = try explore(plan)
precondition(afterDelete.allSatisfy { $0.status == .unknown })

let game = SkiGameDay(points: two.points, segments: two.segments)
precondition(game.runs.count == 2)
let course = game.runs[0]
var round = SkiRound()
round.advance(1, course: course)
precondition(round.distance == 0)
round.playing = true
for _ in 0..<10000 where round.playing {
    if round.passed < course.gates.count { round.target = course.gates[round.passed].offset }
    round.advance(1.0/30, course: course)
}
precondition(round.score == course.gates.count && !round.playing && round.distance == course.length)
var miss = SkiRound()
miss.playing = true
for _ in 0..<10000 where miss.playing { miss.advance(1.0/30, course: course) }
precondition(miss.score < round.score && miss.passed == round.passed)
precondition(miss.finalTime(for:course) == miss.elapsed+Double(miss.missed)*SkiRound.penalty)
precondition(round.finalTime(for:course) == round.elapsed && round.splits.count == course.gates.count)
precondition(round.splits == round.splits.sorted())

// La pente doit se sentir dans le moteur. Ligne droite, même longueur à plat.
func slope(_ grade: Double, tuck: Double = 0, seconds: Double = 6) -> SkiRound {
    let points = (0...60).map { i in
        TrackPoint(time: .distantPast,lat: 45-Double(i)*10/110540,lon: 6,alt: 2000-Double(i)*10*grade,speed: 0)
    }
    let run = SkiCourse(track: points,name: "Pente")!
    var r = SkiRound()
    r.playing = true
    r.tuck = tuck
    for _ in 0..<Int(seconds*60) { r.advance(1.0/60,course: run) }
    return r
}
let flat = slope(0.03), blue = slope(0.18), red = slope(0.35), wall = slope(0.60)
print("Vitesse après 6 s, pentes 3/18/35/60 %",[flat,blue,red,wall].map { Int($0.glide*3.6) })
precondition(flat.glide < blue.glide && blue.glide < red.glide && red.glide < wall.glide)
precondition(abs(wall.grade-0.60) < 0.001 && slope(0.35,tuck: 1).glide > red.glide+0.5)
// Un départ à 6 m/s doit suivre g·sin(θ), hors frottements, sur la première demi-seconde.
let launch = (slope(0.35,seconds: 0.5).glide-6)/0.5
let theory = SkiRound.gravity*0.35/hypot(1,0.35)
precondition(launch < theory && launch > theory-0.8)

// Un saut doit rester balistique, et l'impulsion doit l'allonger.
func leap(boost: Bool) -> (SkiCourse,SkiRound,Double) {
    let points = (0...90).map { i in
        TrackPoint(time: .distantPast,lat: 45-Double(i)*10/110540,lon: 6,alt: 2000-Double(i)*2.5,speed: 0)
    }
    let run = SkiCourse(track: points,name: "Saut")!
    var r = SkiRound(), peak = 0.0
    r.playing = true
    while r.playing && r.landing == nil {
        r.pilot(run,limit: 14)
        if !boost { r.tuck = 0 }
        r.advance(1.0/120,course: run)
        if r.airborne { peak = max(peak,r.height) }
    }
    return (run,r,peak)
}
let (plain,single,peak) = leap(boost: false), (_,popped,higher) = leap(boost: true)
print("Saut",single.landing!.air,single.landing!.length,peak,"impulsion",popped.landing!.air,popped.landing!.length,higher)
precondition(plain.jumps >= 3 && (0.5...1.3).contains(single.landing!.air) && (5...22).contains(single.landing!.length))
precondition(popped.landing!.boosted && popped.landing!.air > single.landing!.air+0.15 && higher > peak)
precondition(!single.airborne && single.height == 0)

// Enfourcher fait tomber, passer loin du piquet fait seulement manquer la porte.
func cross(_ gap: Double) -> SkiRound {
    let gate = course.gates[0]
    var r = SkiRound()
    r.playing = true
    r.target = gate.offset+gap*(gate.offset > 0 ? -1 : 1)
    r.lane = r.target
    while r.playing && r.passed == 0 { r.advance(1.0/120,course: course) }
    return r
}
let through = cross(0), hooked = cross(SkiCourse.Gate.halfWidth+0.01), wide = cross(SkiCourse.Gate.halfWidth+0.2)
precondition(through.score == 1 && through.fall == nil)
precondition(hooked.score == 0 && hooked.fall?.straddled == true && hooked.falls == 1)
precondition(wide.score == 0 && wide.fall == nil)
var upright = hooked
while upright.playing && upright.fall != nil { upright.advance(1.0/60,course: course) }
precondition(upright.falls >= 1 && upright.elapsed-hooked.elapsed > 2 || !upright.playing)

// Épreuves proposées selon la piste.
func events(_ length: Double, _ grade: Double, _ d: Difficulty) -> [SkiEvent] { SkiEvent.allowed(length: length,drop: length*grade,difficulty: d) }
precondition(events(800,0.08,.novice) == [.free] && events(800,0.14,.novice) == [.free,.giant])
precondition(events(800,0.22,.easy) == [.free,.slalom,.giant])
precondition(events(1052,0.32,.intermediate) == [.free,.slalom,.giant,.superG])
precondition(events(2600,0.28,.advanced) == SkiEvent.allCases)

// Inclinaison : zone neutre, avant, arrière, et même angle en paysage.
precondition(abs(SkiTilt.angle(0,-0.7071,-0.7071)-45) < 0.1 && abs(SkiTilt.angle(0.7071,0,-0.7071)-45) < 0.1)
precondition(SkiTilt.controls(47,neutral: 45) == (0,0))
precondition(SkiTilt.controls(65,neutral: 45) == (1,0) && SkiTilt.controls(25,neutral: 45) == (0,1))
print("OK chute, épreuves et inclinaison")

// Les jambes amortissent : la cheville suit la neige, hanche et longueurs d'os restent fixes.
var ride = SkiPose()
for i in 1...240 {
    ride.update(dt: 1.0/60,speed: 16,steering: 0.3,lateral: 0.2,bend: 0,terrain: 0,distance: Float(i)*0.27)
    precondition(abs(ride.slip) <= 0.17)
    for s: Float in [-1,1] {
        let bump = SkiPose.chop(Float(i)*0.27,s*0.17)
        precondition(abs(bump) < 0.018)
        let base = ride.side(s,shoulder: ride.pelvis+SkiPose.V(s*0.215,0.44,0)), moved = SkiPose.absorb(base,bump)
        precondition(moved.hip == base.hip && abs(moved.ankle.y-base.ankle.y-bump) < 0.0001)
        precondition(abs(simd_distance(moved.hip,moved.knee)-0.454) < 0.01 && abs(simd_distance(moved.knee,moved.ankle)-0.432) < 0.01)
    }
}
print("OK amortissement des jambes")

// Son : boucle musicale sans coupure ni saturation, neige muette à l'arrêt.
let song = SkiMusic.render(rate: 22050)
precondition(abs(Double(song.count)/22050-Double(SkiMusic.bars*8)*30/SkiMusic.tempo) < 0.01)
precondition(song.allSatisfy { $0.isFinite && abs($0) < 0.95 } && abs(song[0]-song[song.count-1]) < 0.05)
func loudness(_ set: (inout SnowVoice.Mix) -> Void) -> Float {
    var voice = SnowVoice(rate: 44100), mix = SnowVoice.Mix(), sum: Float = 0
    set(&mix)
    for _ in 0..<44100 {
        let x = voice.next(mix)
        precondition(x.isFinite && abs(x) < 1)
        sum += x*x
    }
    return sqrt(sum/44100)
}
let silent = loudness { _ in }, slow = loudness { $0.glide = 0.3 }, fast = loudness { $0.glide = 0.9 }
let carving = loudness { $0.glide = 0.9; $0.carve = 0.8 }, crash = loudness { $0.falls = 1 }
print("Son",silent,slow,fast,carving,crash)
precondition(silent < 0.001 && slow > 0.005 && fast > slow && carving > fast && crash > 0.03)
print("OK son")

let ghost = SkiGhost(time: round.total,splits: round.splits,trace: round.trace)
let middle = ghost.sample(at: round.elapsed/2)!
precondition(middle.distance > 0 && middle.distance < course.length && ghost.sample(at: 9999) == nil)
let stopped = round.elapsed
round.advance(2,course: course)
precondition(round.elapsed == stopped)
print("OK jeu, départ, inertie, portes, fin et pause")

let relief = try JSONDecoder().decode([String:[[Int?]]].self,
    from: Data(contentsOf: URL(fileURLWithPath: "Skiomigo/ski-relief.json")))
for (id, name) in SkiCatalogue.featured {
    let source = URL(fileURLWithPath: "Skiomigo/Pistes/resort-\(id).json")
    let plan = try JSONDecoder().decode(ResortMap.self, from: Data(contentsOf: source))
    let profiles = relief[id]!
    precondition(profiles.count == plan.runs.count)
    for (p,z) in zip(plan.runs, profiles) {
        precondition(z.count*2 == p.c.count && z.allSatisfy { $0 != nil })
    }
    let entries = SkiCatalogue.entries(plan, heights: profiles)
    let sections = entries.flatMap(\.sections)
    let absent = Set(plan.runs.indices).subtracting(sections)
    let missing = absent.filter { !plan.runs[$0].n.isEmpty }
    print(name, entries.count, "parcours,", sections.count, "/", plan.runs.count, "tronçons, absents", absent.count, "nommés", missing.count)
    precondition(absent.isEmpty && Set(sections).count == sections.count)
    let dem = SkiTerrain(entries.first!.course.track[0])
    let ground = dem.height(0,0)!
    precondition(abs(ground-entries.first!.course.track[0].alt) < 40)
    for entry in entries {
        let c = entry.course
        precondition(c.length.isFinite && c.length > 0 && !c.gates.isEmpty)
        precondition(c.gates.last!.distance < c.length)
        precondition(c.difficulty == entry.difficulty)
        precondition(Double(c.markerCount-1)*100 < c.length && Double(c.markerCount)*100 >= c.length)
        for i in c.gates.indices {
            precondition(abs(c.gates[i].offset)+c.gates[i].half < 0.96)
            if i > 0 {
                precondition(c.interval(before: i) > 15)
                precondition(c.gates[i-1].offset*c.gates[i].offset < 0)
            }
        }
        if c.name == "Edelweiss" && abs(c.track[0].lat-45.23834) < 0.0001 {
            print("Edelweiss", c.gates.count, c.markerCount, c.difficulty, c.shortestInterval)
            precondition(c.difficulty == .intermediate && c.track.count >= 220)
            let mesh = SkiTerrain(c.track[0]).pisteCenters(c,base: c.track[0].alt)
            let start = Int((321*Double(mesh.count-1)/c.length).rounded())
            let delta = mesh[start+8]-mesh[start]
            let grade = -delta.y/hypot(delta.x,delta.z)
            let drop = mesh[0].y-mesh.last!.y
            print("Maillage Edelweiss",grade,drop)
            precondition((0.55...0.68).contains(grade) && abs(drop-341.3) < 1)
            // Les tremplins allongent leur intervalle, donc quelques portes de moins.
            precondition((30...36).contains(c.gates.count) && c.jumps >= 2 && c.markerCount == 11)
            let (reference,points) = SkiMedal.reference(for: c)
            print("Référence Edelweiss",reference,points,"points,",c.jumps,"tremplins")
            precondition(points > 0 && SkiMedal.earned(points: points,reference: points) == .gold && SkiMedal.earned(points: 0,reference: points) == nil)
            precondition(SkiMedal.earned(reference,reference: reference) == .gold)
            precondition(SkiMedal.earned(reference*1.5,reference: reference) == nil)
            for event in c.events {
                let stage = c.staged(event)
                let r = SkiMedal.reference(for: stage)
                print("Épreuve",event,stage.gates.count,"portes, tremplins",stage.jumps,"vitesse max",Int(stage.topSpeed*3.6),"référence",r.time)
                precondition(r.time > 0 && (event == .free) == stage.gates.allSatisfy(\.open) && stage.gates.allSatisfy { abs($0.offset)+$0.half < 0.96 })
                var run = SkiRound()
                run.playing = true
                while run.playing { run.pilot(stage,limit: event == .slalom ? 9 : 14); run.advance(1.0/60,course: stage) }
                precondition(run.clean && run.falls == 0,"\(event)")
            }
            precondition(Set(c.events.map { c.staged($0).recordKey }).count == c.events.count)
            for style in SkiStyle.allCases {
                let r = SkiMedal.reference(for: c,style: style)
                print("Référence",style,r.time,r.points)
                precondition(r.time > 0 && abs(r.time/reference-1) < 0.15 && r.points > 0)
            }
            func ride(_ fps: Double, _ control: (inout SkiRound) -> Void) -> SkiRound {
                var r = SkiRound()
                r.playing = true
                while r.playing { control(&r); r.advance(1/fps,course: c) }
                return r
            }
            for fps in [30.0,60,120] {
                let wild = ride(fps) { r in
                    r.tuck = 1
                    if r.passed < c.gates.count { r.target = c.gates[r.passed].offset }
                }
                let safe = ride(fps) { $0.pilot(c,limit: 13) }
                let straight = ride(fps) { $0.target = 0 }
                print("Géant",Int(fps),"schuss",wild.score,wild.total,"maîtrisé",safe.score,safe.total,"tout droit",straight.total)
                precondition(safe.clean && safe.finalTime(for:c) != nil)
                // Couper tout droit ou ne jamais freiner ne doit jamais payer.
                precondition(wild.score < safe.score && wild.total > reference && straight.total > safe.total)
            }
        }
    }
}

// Deux virages opposés, avec reprise d’appui. Contrôler les longueurs
// fonctionnelles et la symétrie des poses aux deux extrêmes.
func verifyPose(_ direction: Float) -> SkiPose {
    var pose = SkiPose()
    var contacts = [Float]()
    for i in 0..<120 {
        let steer = i < 60 ? -direction : direction
        pose.update(dt: 1/30, speed: 13, steering: steer, lateral: steer,
                    bend: 0.27*steer, terrain: 0, distance: Float(i)*0.43)
        if pose.poleAge >= SkiPose.reach && pose.poleAge < SkiPose.reach+1/30 {
            let s = pose.poleSide
            let shoulder = pose.pelvis + SIMD3<Float>(s*0.215,0.38,-0.23)
            let free = pose.side(s, shoulder: shoulder)
            let foot = SIMD3<Float>(free.tip.x,-SkiPose.clearance,free.tip.z)
            precondition(foot.z < free.ski.z && (foot.x-free.hand.x)*s > 0.3)
            let plant = pose.side(s, shoulder: shoulder, planted: foot)
            precondition(plant.tip == foot)
            precondition(abs(sqrt(((plant.hand-foot)*(plant.hand-foot)).sum())-1.22) < 0.001)
            contacts.append(s)
        }
        for side: Float in [-1,1] {
            let joints = pose.side(side, shoulder: pose.pelvis + [0.2*side,0.44,-0.16])
            func length(_ d: SIMD3<Float>) -> Float { sqrt((d*d).sum()) }
            precondition(abs(length(joints.tip-joints.hand)-1.22) < 0.001)
            precondition(abs(length(joints.ankle-joints.knee)-0.432) < 0.002)
            precondition(abs(length(joints.hip-joints.knee)-0.454) < 0.002)
            precondition(abs(length(joints.elbow-joints.hand)-0.315) < 0.002)
            precondition(joints.tip.y >= -SkiPose.clearance-0.001 && joints.ski.y == 0)
        }
    }
    precondition(contacts == [-direction,direction])
    return pose
}
let leftPose = verifyPose(-1), rightPose = verifyPose(1)
precondition(leftPose.turn < -0.9 && rightPose.turn > 0.9)
precondition(abs(leftPose.pelvis.x + rightPose.pelvis.x) < 0.001)
print("OK flexion, transfert d’appui, articulations et bâtons")

// Enchaînement régulier à deux cadences de rendu. La pointe prépare le
// virage, touche devant la chaussure et revient derrière après la reprise.
func verifyPoleCycle(fps: Int) -> [Float] {
    var pose = SkiPose()
    var contacts = [Float]()
    let dt = 1/Float(fps)
    for i in 0..<(8*fps) {
        let t = Float(i)*dt
        let lateral = 0.62*sin(t * .pi / 1.4)
        let oldAge = pose.poleAge
        pose.update(dt: dt, speed: 14, steering: lateral*0.31, lateral: lateral,
                    bend: 0, terrain: 0, distance: 14*t)
        let s = pose.poleSide
        guard s != 0 else { continue }
        let joints = pose.side(s, shoulder: pose.pelvis + [s*0.215,0.41,-0.17])
        if oldAge < SkiPose.reach && pose.poleAge >= SkiPose.reach {
            precondition(joints.tip.z < joints.ski.z)
            precondition(abs(joints.tip.y+SkiPose.clearance) < 0.012)
            contacts.append(s)
        }
        if pose.poleAge > 0.55 {
            precondition(joints.tip.z > joints.ski.z && joints.tip.y > 0)
        }
    }
    return contacts
}
// Posture de chaque discipline au plus fort d'un virage à droite puis à gauche.
func angle(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Float {
    let u = a-b, v = c-b
    return acos((u*v).sum()/sqrt((u*u).sum()*(v*v).sum()))*180 / .pi
}
for style in SkiStyle.allCases {
    for direction: Float in [1,-1] {
        var pose = SkiPose()
        pose.style = style
        for i in 0..<90 {
            pose.update(dt: 1/60,speed: 17,steering: direction,lateral: direction,bend: 0,terrain: 0,distance: Float(i)*0.28)
            for s: Float in [-1,1] {
                let j = pose.side(s,shoulder: pose.pelvis+[0.2*s,0.42,-0.15])
                func length(_ d: SIMD3<Float>) -> Float { sqrt((d*d).sum()) }
                precondition(abs(length(j.hip-j.knee)-0.454) < 0.002 && abs(length(j.ankle-j.knee)-0.432) < 0.002,"\(style)")
            }
        }
        let inner = pose.side(direction,shoulder: pose.pelvis+[0.2*direction,0.42,-0.15])
        let outer = pose.side(-direction,shoulder: pose.pelvis+[-0.2*direction,0.42,-0.15])
        let inside = angle(inner.hip,inner.knee,inner.ankle), outside = angle(outer.hip,outer.knee,outer.ankle)
        print("Posture",style,direction > 0 ? "droite" : "gauche","genou extérieur",Int(outside),"intérieur",Int(inside))
        switch style {
        // Moyennes publiées en géant : 122° à l'extérieur, 88° à l'intérieur.
        case .alpine: precondition(abs(outside-122) < 12 && abs(inside-88) < 12)
        case .telemark: precondition(outer.ski.z < inner.ski.z-0.4 && inner.heel > 0.5 && outer.heel < 0.05 && inside < outside)
        case .monoski: precondition(abs(inner.ski.z-outer.ski.z) < 0.001 && inner.heel == 0)
        case .snowboard: precondition(inside < 150 && outside < 150 && pose.poleSide == 0)
        }
    }
}
print("OK quatre disciplines")
let turns = verifyPoleCycle(fps: 30)
precondition(turns.count >= 5 && turns == verifyPoleCycle(fps: 60))
print("OK plantés alternés à 30 et 60 images/s")

// Deux pistes de même pente, orientées vers le nord et le sud.
for sun in [SkiSun.morning,SkiSun.evening] {
    let north = SIMD3<Float>(0,1,-0.4)
    let south = SIMD3<Float>(0,1,0.4)
    let northLight = max(0,(north*sun).sum())/sqrt(1.16)
    let southLight = max(0,(south*sun).sum())/sqrt(1.16)
    precondition(northLight == 0 && southLight > 0.35)
    precondition(SkiSun.visibility(toward:sun) { _,_ in 0 } == 1)
    precondition(SkiSun.visibility(toward:sun) { _,z in z > 200 && z < 320 ? 150 : 0 } == 0)
    print("Soleil, pente 40 %, nord",northLight,"sud",southLight)
}

// Vérifier chaque bloc compressé et les conditions réelles d'entrée en 3D.
let europeAreas = try JSONDecoder().decode([Resort].self, from: Data(contentsOf:
    URL(fileURLWithPath:"Skiomigo/europe-index.json")))
precondition(europeAreas.count > 2000 && Set(europeAreas.map(\.id)).count == europeAreas.count)
var coveredRuns = 0
var importedRuns = 0, assembledRuns = 0, eligibleRuns = 0, terrainRuns = 0
for area in europeAreas {
    guard let map = EuropePistes.plan(area) else { fatalError(area.id) }
    precondition(map.runs.count == area.runCount && map.lifts.count == area.liftCount)
    precondition(map.runs.allSatisfy { $0.z?.count == $0.c.count/2 && $0.z?.contains(nil) == false })
    importedRuns += map.runs.count
    let entries = SkiCatalogue.entries(map, heights: [])
    assembledRuns += entries.count
    guard let start = entries.first?.course.track.first else { continue }
    let terrain = SkiTerrain(start)
    let scale = 111320 * cos(start.lat * .pi / 180)
    for entry in entries where entry.course.length > 35 {
        eligibleRuns += 1
        let track = entry.course.track
        let p = track[0]
        if [track[track.count/2],track.last!].allSatisfy({
            terrain.height(($0.lon-start.lon)*scale,(start.lat-$0.lat)*110540) != nil
        }) { coveredRuns += 1 }
        if let h = terrain.height((p.lon-start.lon)*scale,(start.lat-p.lat)*110540),
           abs(h-p.alt) < 180 { terrainRuns += 1 }
    }
}
print("Europe", europeAreas.count, importedRuns, assembledRuns, eligibleRuns, terrainRuns, coveredRuns)
precondition(eligibleRuns > 20000 && terrainRuns == eligibleRuns && coveredRuns == eligibleRuns)
