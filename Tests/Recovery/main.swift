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
legacy.stats.verticalDrop = 9000
legacy.stats.runCount = 18
legacy.stats.duration = 570
legacy.stats.calories = 850
legacy.segments[1].vertical = 9000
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
precondition(corrected.stats.duration == 570 && corrected.stats.calories == 850)
precondition(corrected.points.count == 600 && corrected.runs[0].end == 599 && reopened.original(legacy.id)?.points == legacy.points)
precondition(corrected.runs[0].vertical == 300 && corrected.forJournal().stats == corrected.stats)
precondition(SkiDaySummary(reopened.sessions[0]).verticalDrop == 300)
precondition(DayTrack(day: start, sessions: reopened.day(start)).segments.last?.vertical == 300)
let after = try Data(contentsOf: originalURL)
precondition(before == after)
print("OK ancienne sortie unique, détail, résumé, replay et conservation du fichier original")
// Après une pause, plusieurs mesures décalées de plus de 1 km sur place.
var pausedTrip = phone
pausedTrip.points[1].alt -= 150
for i in 200...600 { pausedTrip.points[i].time += 13 }
for i in 200...202 { pausedTrip.points[i].alt += 1000 }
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
    if round.passed < course.gates.count { round.steer = round.steer(toward: course.gates[round.passed].offset) }
    round.advance(1.0/30, course: course)
}
precondition(round.score == course.gates.count && !round.playing && round.distance == course.length)
var miss = SkiRound()
miss.playing = true
// Sur pente douce, tout droit passe partout : longer le bord pour manquer.
miss.steer = 1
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
// Le départ doit suivre g·sin(θ), hors frottements, sur la première demi-seconde.
let launch = (slope(0.35,seconds: 0.5).glide-SkiRound.launch)/0.5
let theory = SkiRound.gravity*0.35/hypot(1,0.35)
precondition(launch < theory && launch > theory-1)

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
// L'appel du saut : geste de frein sur le tremplin, dans chaque commande, sans
// perdre de vitesse. Sans ce geste, aucune impulsion, même au joystick.
let open = plain.staged(.free)
func hop(_ mode: SkiControls.Mode, tap: Bool) -> SkiRound {
    var k = SkiControls(), r = SkiRound(), down = false
    k.mode = mode; r.playing = true
    r.lane = mode == .lanes ? 0 : open.gates.first { $0.jump != nil }!.offset
    if mode == .lanes { k.began(8,x: open.gates[0].offset < 0 ? 60 : 300,y: 400); k.ended(8) }
    if mode == .slide || mode == .stick { k.began(9,x: 100,y: 400) }
    while r.playing && r.landing == nil {
        let on = tap && !r.airborne && r.lift > 0.15
        if on != down {
            down = on
            switch mode {
            case .arrows: if on { k.began(1,x: 60,y: 500); k.began(2,x: 320,y: 500) } else { k.ended(1); k.ended(2) }
            case .stick: if on { k.began(1,x: 230,y: 500) } else { k.ended(1) }
            case .lanes: if on { k.began(1,x: 180,y: 400); k.moved(1,x: 180,y: 460) } else { k.cancelled(1) }
            default: if on { k.began(1,x: 300,y: 500) } else { k.ended(1) }
            }
        }
        k.update(1.0/60,roll: 0,round: &r); r.advance(1.0/60,course: open)
    }
    return r
}
for mode in SkiControls.Mode.allCases {
    let flat = hop(mode,tap: false), pushed = hop(mode,tap: true)
    print("Appel",mode,flat.landing!.air,pushed.landing!.air,flat.landing!.boosted,pushed.landing!.boosted,pushed.falls)
    precondition(!flat.landing!.boosted && pushed.landing!.boosted && pushed.falls == 0)
    precondition(pushed.landing!.air > flat.landing!.air+0.1 && pushed.glide > flat.glide-1.5)
}

// Un virage carvé garde la vitesse. Le même en freinant dérape : plus court et plus lent.
func bend(_ brake: Double) -> (SkiRound,Double) {
    var r = SkiRound(), skid = 0.0
    r.playing = true; r.glide = 20; r.lane = -0.7; r.distance = 5
    for _ in 0..<72 { r.steer = 0.9; r.brake = brake; r.advance(1.0/120,course: plain); skid = max(skid,r.skid) }
    return (r,skid)
}
let (carved,clean_) = bend(0), (skidded,dirty) = bend(1)
print("Carvé",carved.glide,carved.heading,clean_,"dérapé",skidded.glide,skidded.heading,dirty)
precondition(carved.glide > 19.4 && clean_ < 0.1 && skidded.glide < 17.5 && dirty > 0.8 && skidded.heading > carved.heading*1.25)

// Figures : un appui en l'air suffit, rien ne part tout seul, et une figure
// lancée trop tard finit en chute.
func stunt(at delay: Double, limit: Double = 20, _ press: (inout SkiRound) -> Void) -> SkiRound {
    var r = SkiRound(), since = -1.0
    r.playing = true
    while r.playing && r.landing == nil && r.fall == nil {
        if r.airborne { since = max(0,since); since += 1.0/120 } else { since = -1 }
        if since < 0 { r.pilot(plain,limit: limit) } else { r.steer = 0; r.brake = 0; if since > delay && since < delay+0.1 { press(&r) } }
        r.advance(1.0/120,course: plain)
    }
    return r
}
let quiet = stunt(at: 0.05) { _ in }, whirl = stunt(at: 0.05) { $0.steer = 0.5 }, loop = stunt(at: 0.05) { $0.brake = 1 }
print("Figures",quiet.landing!.air,quiet.landing!.points,whirl.landing?.points ?? -1,loop.landing?.points ?? -1)
precondition(quiet.landing!.spins == 0 && quiet.landing!.flips == 0 && quiet.spin == 0)
precondition(whirl.landing?.spins == 1 && whirl.landing!.points >= quiet.landing!.points+200)
precondition(loop.landing?.flips == 1 && loop.landing!.points >= quiet.landing!.points+300)
precondition(stunt(at: quiet.landing!.air-0.56) { $0.brake = 1 }.fall != nil)
precondition(stunt(at: quiet.landing!.air-0.25) { $0.brake = 1; $0.steer = 1 }.fall == nil)

// Tutoriel : chaque étape se valide avec les vrais contacts, et seulement ainsi.
var pupil = SkiRound(), hands = SkiControls(), lesson = SkiLesson(mode: .arrows), clockwork = 0.0
pupil.playing = true; pupil.training = true  // comme dans l’app
func school(_ seconds: Double) { for _ in 0..<Int(seconds*60) { hands.update(1/60,round: &pupil); pupil.advance(1/60,course: plain); lesson.watch(pupil,1/60); clockwork += 1/60 } }
school(1); precondition(lesson.step == .carve && lesson.progress == 0)
hands.began(1,x: 40,y: 500); school(0.9); hands.ended(1); hands.began(2,x: 330,y: 500); school(0.9); hands.ended(2)
precondition(lesson.step == .schuss)
school(1); for i in 0..<4 { hands.began(3,x: i%2 == 0 ? 40 : 330,y: 500); school(0.3); hands.ended(3); school(0.3) }
precondition(lesson.step == .skid,"\(lesson)")
school(1); hands.began(4,x: 40,y: 500); school(0.4); hands.began(5,x: 330,y: 500); school(0.8); precondition(pupil.heading < 0); hands.ended(4); hands.ended(5)
precondition(lesson.step == .brake,"\(lesson)")
school(1); hands.began(6,x: 40,y: 500); hands.began(7,x: 330,y: 500); school(0.8); hands.ended(6); hands.ended(7)
// Pendant l'entraînement la vitesse est bridée, puis le tutoriel terminé la libère.
var held = SkiRound(); held.training = true
precondition(held.limit(on: plain) == SkiRound.trainingSpeed && !held.ranked)
held.released = true
precondition(held.limit(on: plain) == plain.topSpeed && !held.ranked)
precondition(lesson.step == .trick && SkiLesson(mode: .lanes).steps.count == 3)

// Enfourcher fait tomber, passer loin du piquet fait seulement manquer la porte.
func cross(_ gap: Double) -> SkiRound {
    let gate = course.gates[0]
    var r = SkiRound()
    r.playing = true
    r.lane = gate.offset+gap*(gate.offset > 0 ? -1 : 1)
    while r.playing && r.passed == 0 { r.advance(1.0/120,course: course) }
    return r
}
let through = cross(0), hooked = cross(SkiCourse.Gate.halfWidth+0.01), wide = cross(SkiCourse.Gate.halfWidth+0.2)
precondition(through.score == 1 && through.fall == nil)
precondition(hooked.score == 0 && hooked.fall?.straddled == true && hooked.falls == 1)
precondition(wide.score == 0 && wide.fall == nil)
// Le fanion fait 82 cm : le traverser fait tomber sur toute sa largeur, pas seulement au piquet.
for x in [0.0,0.03,0.06,0.09] { precondition(cross(SkiCourse.Gate.halfWidth+x).falls == 1) }
var upright = hooked
while upright.playing && upright.fall != nil { upright.advance(1.0/60,course: course) }
precondition(upright.falls >= 1 && upright.elapsed-hooked.elapsed > 2 || !upright.playing)

// Épreuves proposées selon la piste.
func events(_ length: Double, _ grade: Double, _ d: Difficulty) -> [SkiEvent] { SkiEvent.allowed(length: length,drop: length*grade,difficulty: d) }
precondition(events(800,0.08,.novice) == [.free] && events(800,0.14,.novice) == [.free,.giant])
precondition(events(800,0.22,.easy) == [.free,.slalom,.giant])
precondition(events(1052,0.32,.intermediate) == [.free,.slalom,.giant,.superG])
precondition(events(2600,0.28,.advanced) == SkiEvent.allCases)

// Inclinaison : même roulis debout et presque à plat, référence moyenne, tremblements filtrés.
precondition(abs(SkiTilt.roll(0.5,-0.866,0)-30) < 0.1 && abs(SkiTilt.roll(0.5,0,-0.866)-30) < 0.1)
// Sans appui, les skis suivent la pente avec un léger retard : ni rail, ni éjection.
func trail(_ turn: Double) -> SkiCourse {
    var east = 0.0, north = 0.0, angle = 0.0, points = [TrackPoint]()
    for i in 0...260 {
        points.append(TrackPoint(time: Date(timeIntervalSince1970: Double(i)),lat: 45+north/110540,lon: 6+east/(111320*cos(45 * .pi/180)),alt: 2500-Double(i)*1.5,speed: 10))
        if i > 30 { angle += turn*5 }
        east += 5*sin(angle); north += 5*cos(angle)
    }
    return SkiCourse(track: points,name: nil,event: .free)!
}
let straight = trail(0)
// Relâcher sur une ligne droite : un arrondi d'un côté ou de l'autre ne change rien.
do {
    let ends = [-1e-12,0,1e-12].map { hand -> Double in
        var r = SkiRound(); r.playing = true; r.glide = 14
        for _ in 0..<40 { r.steer = 1; r.advance(1.0/60,course: straight) }
        for _ in 0..<60 { r.steer = hand; r.advance(1.0/60,course: straight) }
        return r.lane
    }
    precondition(abs(ends[0]-ends[1]) < 1e-9 && abs(ends[2]-ends[1]) < 1e-9,"retour des skis irrégulier : \(ends)")
    // Longer le bord tout droit : pas de frein au hasard. S'y laisser porter freine toujours.
    let edge = [-1e-12,0,1e-12,1].map { hand -> Double in
        var r = SkiRound(); r.playing = true; r.glide = 14; r.lane = 0.86
        for _ in 0..<60 { r.steer = hand; r.advance(1.0/60,course: straight) }
        return r.glide
    }
    precondition(abs(edge[0]-edge[1]) < 1e-9 && abs(edge[2]-edge[1]) < 1e-9 && edge[3] < edge[1]-1.5,"frein du bord irrégulier : \(edge)")
}
for side in [-1.0,1] {
    let bent = trail(side/120)
    var r = SkiRound(); r.playing = true; r.glide = 14
    while r.distance < 150 { r.advance(1.0/60,course: bent) }
    r.glide = 14
    let from = r.lane
    for _ in 0..<120 { r.advance(1.0/60,course: bent) }
    print("Virage à",side > 0 ? "droite" : "gauche","sans appui : ligne",from,"→",r.lane,"cap",r.heading)
    precondition(r.steer == 0 && (-0.3 ... -0.08).contains((r.lane-from)*side))
    // Un appui franc ramène à l'intérieur du virage.
    for _ in 0..<90 { r.steer = side; r.advance(1.0/60,course: bent) }
    precondition(r.lane*side > 0.3 && r.heading*side > 0)
}
do {
    var tilt = SkiTilt(), worst = 0.0
    precondition(tilt.value == nil)
    for i in 0..<60 { tilt.read(4+(i.isMultiple(of: 2) ? 0.6 : -0.6),dt: 0.01); tilt.settle() }
    tilt.calibrate()
    for i in 0..<100 { tilt.read(4+(i.isMultiple(of: 2) ? 0.6 : -0.6),dt: 0.01); worst = max(worst,abs(tilt.value!)) }
    precondition(worst < 0.07)
    for _ in 0..<12 { tilt.read(4+SkiTilt.full,dt: 0.01) }
    precondition(tilt.value! > 0.8)
}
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

/// Vraies séquences de contacts, du doigt posé au déplacement du skieur.
func controlTests(_ real: SkiCourse) {
    // Les gestes se mesurent sur une piste droite. Sur une piste qui tourne,
    // garder la ligne demande d'appuyer.
    let c = straight
    func setup(_ mode: SkiControls.Mode, width: Double = 375) -> (SkiControls,SkiRound) {
        var k = SkiControls(), r = SkiRound()
        k.mode = mode; k.width = width
        r.playing = true; r.glide = 14
        return (k,r)
    }
    for fps in [30.0,60,120] {
        let dt = 1/fps
        func play(_ seconds: Double, _ k: inout SkiControls, _ r: inout SkiRound) {
            for _ in 0..<Int((seconds*fps).rounded()) { k.update(dt,round: &r); r.advance(dt,course: c) }
        }
        for width in [375.0,669] {
            // Flèches : effet dès la première image, côté opposé, lâcher sans dépassement.
            var (k,r) = setup(.arrows,width: width)
            k.began(1,x: width-30,y: 500)
            play(dt,&k,&r)
            precondition(r.steer > 0.25 && r.heading > 0 && r.lane > 0 && r.brake == 0)
            play(0.6,&k,&r)
            precondition(r.steer == 1 && r.heading > 0.4)
            k.ended(1)
            var lowest = 1.0
            for _ in 0..<Int(1.2*fps) { play(dt,&k,&r); lowest = min(lowest,r.heading) }
            precondition(lowest >= 0 && r.heading < 0.03 && r.tuck == 1)
            // Changement rapide : le second pouce se pose avant que le premier se lève.
            (k,r) = setup(.arrows,width: width)
            k.began(1,x: 30,y: 500); play(0.4,&k,&r)
            k.began(2,x: width-30,y: 500); play(0.1,&k,&r)
            precondition(r.steer > 0 && r.brake == 0)
            k.ended(1); play(0.1,&k,&r)
            precondition(r.steer > 0 && r.brake == 0)
            k.ended(2); play(0.05,&k,&r)
            // Deux pouces ensemble : frein immédiat, lever décalé sans virage parasite.
            k.began(3,x: 30,y: 500); k.began(4,x: width-30,y: 500); play(dt,&k,&r)
            precondition(r.brake == 1)
            play(0.5,&k,&r); k.ended(3); play(0.05,&k,&r)
            precondition(r.brake == 0 && abs(r.steer) < 0.35)
            k.ended(4); play(dt,&k,&r)
            precondition(r.steer == 0)
        }
        // Un appui plus court qu'une image compte. Un pouce peut changer de côté.
        var (k,r) = setup(.arrows)
        k.began(1,x: 340,y: 500); k.ended(1); play(dt,&k,&r)
        precondition(r.steer > 0); play(dt,&k,&r); precondition(r.steer == 0)
        k.began(2,x: 340,y: 500); play(0.1,&k,&r); k.moved(2,x: 100,y: 500); play(dt,&k,&r)
        precondition(r.steer < 0)
        // Contact jamais annoncé, contact perdu, annulation par le système.
        k.cancelled(2); k.moved(7,x: 340,y: 500); play(dt,&k,&r); precondition(r.steer > 0)
        k.keep([]); play(dt,&k,&r); precondition(r.steer == 0)

        // Appuis courts : correction fine, puis virage franc, indépendants de la cadence.
        // Un appui ne doit jamais faire traverser la piste, à aucune vitesse.
        for speed in [8.0,14,20,26] {
            func press(_ time: Double) -> Double {
                var (k,r) = setup(.arrows)
                r.glide = speed; r.lane = -0.8
                k.began(1,x: 340,y: 500); play(time,&k,&r); k.ended(1); play(1.5,&k,&r)
                return (r.lane+0.8)*9
            }
            let taps = [0.1,0.25,0.5,1.0].map(press)
            if fps == 60 { print("Appuis 0,1 / 0,25 / 0,5 / 1 s à",Int(speed*3.6),"km/h",taps.map { ($0*100).rounded()/100 },"m") }
            precondition((0.1...0.6).contains(taps[0]) && (0.4...1.5).contains(taps[1]) && (1.2...3.8).contains(taps[2]) && (3...8.3).contains(taps[3]))
        }

        // Un pouce : le contact seul ne tourne pas, où qu'il soit. Le demi-tour répond tout de suite.
        for x in [20.0,180,360] {
            (k,r) = setup(.slide)
            k.began(1,x: x,y: 500); play(0.3,&k,&r)
            precondition(r.steer == 0 && r.lane == 0)
            k.moved(1,x: x+10,y: 500); play(dt,&k,&r)
            let fine = r.steer
            k.moved(1,x: x+260,y: 500); play(dt,&k,&r)
            precondition(fine > 0 && fine < 0.16 && r.steer == 1)
            k.moved(1,x: x+260-SkiControls.reach-20,y: 500); play(dt,&k,&r)
            precondition(r.steer < 0 && r.brake == 0)
            k.ended(1); k.began(1,x: 90,y: 480); play(dt,&k,&r)
            precondition(r.steer == 0)
        }
        // Second pouce : frein sans perdre la direction, puis relais sans à-coup.
        (k,r) = setup(.slide)
        k.began(1,x: 100,y: 500); k.moved(1,x: 140,y: 500); k.began(2,x: 330,y: 500); play(dt,&k,&r)
        precondition(r.brake == 1 && r.steer > 0.3)
        k.ended(1); play(dt,&k,&r); precondition(r.brake == 0 && r.steer == 0)
        k.moved(2,x: 300,y: 500); play(dt,&k,&r); precondition(r.steer < 0)
        // Joystick : direction et vitesse indépendantes, dans les deux ordres de lever.
        (k,r) = setup(.stick)
        k.began(1,x: 90,y: 500); k.moved(1,x: 40,y: 500); k.began(2,x: 340,y: 500); play(dt,&k,&r)
        precondition(r.steer < -0.5 && r.tuck == 1 && r.brake == 0)
        k.moved(2,x: 230,y: 500); play(dt,&k,&r); precondition(r.brake == 1 && r.tuck == 0 && r.steer < -0.5)
        k.ended(1); play(dt,&k,&r); precondition(r.brake == 1 && r.steer == 0)
        k.ended(2); play(dt,&k,&r); precondition(r.brake == 0)
        // Arcade : plusieurs lignes dans un même glissement, et retour immédiat.
        (k,r) = setup(.lanes)
        k.began(1,x: 180,y: 500); k.moved(1,x: 200,y: 500); precondition(k.line == 1)
        k.moved(1,x: 140,y: 500); precondition(k.line == 0)
        k.moved(1,x: 80,y: 500); precondition(k.line == -1)
        k.ended(1); k.began(2,x: 300,y: 500); k.ended(2); precondition(k.line == 0)
        k.began(3,x: 300,y: 500); k.ended(3); play(1.5,&k,&r)
        precondition(abs(r.lane-SkiControls.step(.giant)) < 0.03)
        // Balayage vif, livré en un seul mouvement : deux crans, pas un.
        k.began(4,x: 250,y: 500); k.moved(4,x: 160,y: 500); k.ended(4)
        precondition(k.line == -1)
        // Départ : un doigt déjà posé et décalé part du neutre.
        (k,r) = setup(.slide)
        k.began(1,x: 100,y: 500); k.moved(1,x: 160,y: 500); k.rest(); play(dt,&k,&r)
        precondition(r.steer == 0)
    }
    print("OK commandes : contacts simultanés, appuis courts, demi-tours et pertes de contact")

    // Neige profonde : plus lente, sans porte, record séparé, et toujours dirigeable.
    let soft = SkiCourse(track: c.track,name: c.name,difficulty: c.difficulty,profiled: c.profiled,event: .giant,powder: true)!, packed = c.staged(.free)
    precondition(soft.event == .free && soft.gates.allSatisfy(\.open) && soft.recordKey != packed.recordKey && soft.staged(.giant).powder)
    let slow = SkiMedal.reference(for: soft).time, fast = SkiMedal.reference(for: packed).time
    print("Poudreuse",slow,"damé",fast)
    precondition(slow > fast*1.05 && slow < fast*2)

    // Trois neiges : records séparés, bosses réservées aux pentes, portillon et arrivée plats.
    do {
        let level = Difficulty.allCases.map { d in SkiCourse(track: c.track,name: c.name,difficulty: d,profiled: c.profiled)!.snows }
        precondition(level[0] == [.groomed,.powder] && level[1] == level[0] && level[2] == SkiSnow.allCases && level[3] == SkiSnow.allCases)
        func slope(_ grade: Double, wild: Bool = false) -> SkiCourse {
            var track = [TrackPoint]()
            for i in 0...170 {
                let d = Double(i)*6
                track.append(TrackPoint(time: Date(timeIntervalSince1970: Double(i)),lat: 45-d/110540,lon: 6,alt: 2500-d*grade,speed: 0))
            }
            return SkiCourse(track: track,name: "Mur",difficulty: .advanced,profiled: true,event: .free,powder: wild)!
        }
        let wall = slope(0.5), field = wall.staged(.giant,snow: .moguls), deep = wall.staged(.free,snow: .powder)
        precondition(field.snow == .moguls && field.event == .free && field.gates.isEmpty && field.staged(.slalom).snow == .moguls)
        precondition(Set([wall,field,deep].map(\.recordKey)).count == 3 && field.staged(.giant,snow: .groomed).recordKey == wall.staged(.giant).recordKey)
        precondition(field.recordKey.range(of: #"^free\.v[2345]\.[0-9a-f]{1,16}$"#,options: .regularExpression) != nil)
        precondition(slope(0.5,wild: true).snows == [.powder,.moguls] && slope(0.5,wild: true).snow == .powder)
        let moguls = field.moguls!
        var highest = 0.0
        for d in stride(from: 0.0,through: field.length,by: 0.7) {
            for lane in stride(from: -1.2,through: 1.2,by: 0.1) {
                let rise = moguls.height(d,lane: lane).rise
                precondition(rise >= 0 && rise < 1.1 && (abs(lane) < 1.12 || rise == 0))
                if d < 6 || d > field.length-5 { precondition(rise < 0.06,"\(d) \(rise)") }
                highest = max(highest,rise)
            }
        }
        precondition(highest > 0.6)
        /// Trois façons de skier : tout droit, dans les creux, ou à 32 km/h.
        func ski(_ course: SkiCourse, _ style: Int) -> SkiRound {
            var r = SkiRound(); r.playing = true; r.event = .free
            while r.playing && r.elapsed < 400 {
                r.steer = r.steer(toward: style == 1 ? r.rut(course) : 0)
                r.tuck = style == 0 && course.moguls != nil ? 1 : 0
                r.brake = style == 2 && !r.airborne ? min(1,max(0,(r.glide-9)*0.6)) : 0
                r.advance(1.0/60,course: course)
            }
            precondition(!r.playing)
            return r
        }
        let medium = slope(0.35).staged(.free,snow: .moguls), straight = ski(medium,0), ruts = ski(medium,1), calm = ski(field,2), reckless = ski(field,0)
        print("Bosses 35 % : tout droit",straight.elapsed,"dans les creux",ruts.elapsed,"| 50 % : prudent",calm.falls,"chute, tout schuss",reckless.falls,"chutes")
        precondition(ruts.elapsed < ski(medium,3).elapsed && ruts.falls == 0 && calm.falls == 0 && reckless.falls > 0)
        precondition(ski(slope(0.35),3).elapsed < ruts.elapsed)
        let goal = SkiMedal.reference(for: field).time
        precondition(goal > SkiMedal.reference(for: wall).time && goal < calm.elapsed)
        print("OK neiges : damée, poudreuse et bosses")
    }

    // Un joueur à 0,2 s de réaction et aux gestes imprécis doit maîtriser sa ligne.
    // Ce test ne remplace pas une vraie partie. Il empêche le retour des oscillations.
    for mode in [SkiControls.Mode.arrows,.slide] {
        let c = real
        for fps in [30.0,60] {
            var gates = 0, seeds = 8
            for seed in 1...seeds {
                var noise = UInt64(seed)*7919
                func random() -> Double {
                    noise = noise &* 6364136223846793005 &+ 1442695040888963407
                    return Double(noise >> 40)/Double(1 << 24)*2-1
                }
                var (k,r) = setup(mode)
                r = SkiRound(); r.playing = true
                var past = [SkiRound](), next = 0.0, side = 0, brake = false, down = Set<Int>(), thumb = 0.0, want = 0.0, t = 0.0
                func key(_ id: Int, _ on: Bool, _ x: Double) {
                    if on, !down.contains(id) { down.insert(id); k.began(id,x: x,y: 500) }
                    if !on, down.contains(id) { down.remove(id); k.ended(id) }
                }
                while r.playing {
                    var small = r; small.playing = false
                    past.append(small)
                    if past.count > Int(0.2*fps) { past.removeFirst() }
                    let s = past[0]
                    if t >= next {
                        next = t+0.14+0.04*random()
                        let aim = r.passed < c.gates.count ? c.gates[r.passed].offset*0.9+random()*0.06 : 0
                        let gap = (r.passed < c.gates.count ? c.gates[r.passed].distance : c.length)-s.distance-s.glide*0.16
                        // Le joueur voit la piste tourner : il vise la porte dans le paysage.
                        let need = atan2((aim-s.lane-s.lateralSpeed*0.16)*9,max(4,gap*0.72))+c.bend(at: s.distance+gap/2)*gap/2, now = (s.heading+r.heading)/2
                        side = need-now > 0.09 ? 1 : need-now < -0.09 ? -1 : 0
                        brake = (mode == .slide || abs(need-now) < 0.22) && s.glide > (brake ? 12.5 : 15.5)
                        want = max(-62,min(62,s.command(need)*62+random()*6))
                    }
                    if mode == .arrows { key(1,brake || side < 0,40); key(2,brake || side > 0,330) }
                    else { thumb += max(-420/fps,min(420/fps,want-thumb)); key(1,true,140); k.moved(1,x: 140+thumb,y: 500); key(2,brake,320) }
                    k.update(1/fps,round: &r); r.advance(1/fps,course: c); t += 1/fps
                }
                gates += r.score
                if r.finalTime(for: c) == nil { seeds = 0 }
            }
            print("Joueur à 0,2 s",mode,Int(fps),Double(gates)/8,"portes sur",c.gates.count)
            precondition(seeds == 8 && Double(gates)/8 > Double(c.gates.count)-1)
        }
    }
    // Entraînement : allure limitée, piquet sans chute, hors classement.
    var r = SkiRound(); r.playing = true; r.training = true; r.tuck = 1
    r.lane = real.gates[0].offset-(real.gates[0].offset > 0 ? 1 : -1)*(real.gates[0].half+0.01)
    while r.playing { r.advance(1.0/60,course: real) }
    precondition(r.top <= SkiRound.trainingSpeed && !r.ranked && r.missed > 0 && r.falls == 0 && r.bumped != nil)
}

let relief = try JSONDecoder().decode([String:[[Int?]]].self,
    from: Data(contentsOf: URL(fileURLWithPath: "Skiomigo/ski-relief.json")))
// Deux ou trois pistes dans une petite station, six dans une grosse, une
// trentaine dans un domaine qui en relie plusieurs.
precondition([10,26,60,100,368].map(SkiCatalogue.quota) == [2,3,6,6,32])
do {
    // Un départ plat est sauté : 200 m à 2 %, puis 600 m à 25 %.
    func line(_ flat: Double) -> [TrackPoint] {
        (0...160).map { i in
            let d = Double(i)*5
            return TrackPoint(time: .distantPast,lat: 45-d/110540,lon: 6,alt: 2000-min(d,flat)*0.02-max(0,d-flat)*0.25,speed: 0)
        }
    }
    let flat = SkiCatalogue.launched(line(200)), steep = SkiCatalogue.launched(line(0))
    precondition(steep.count == 161 && abs(flat[0].distance(to: line(200)[0])-170) < 35)
    // Les Karellis : vrai relief, vraie forêt, vrais bâtiments, pas de cassure
    // de plus de 20 points que seule une route d'été expliquerait.
    let id = "a3f181286a589320"
    let plan = try JSONDecoder().decode(ResortMap.self,from: Data(contentsOf: URL(fileURLWithPath: "Skiomigo/Pistes/resort-\(id).json")))
    let kept = SkiCatalogue.main(SkiCatalogue.entries(plan,heights: relief[id]!))
    precondition(kept.count == 3 && kept.allSatisfy(\.detailed))
    for entry in kept {
        precondition(entry.course.bumps.allSatisfy { $0.after-$0.before < 0.22 },"\(entry.name)")
        let c = entry.course, dem = SkiTerrain(c.track[0]), end = c.point(at: c.length)
        precondition(dem.surveyed(end.east,-end.north))
        let near = dem.buildings([end.east-900,-end.north-900],[end.east+900,-end.north+900])
        precondition(near.count > 8 && near.allSatisfy { $0.length >= $0.width && $0.width > 1 && $0.height < 64 })
        print("Karellis",entry.name,c.bumps.count,"bosses",near.count,"bâtiments près de l'arrivée")
    }
}
var edelweiss = 0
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
    let main = SkiCatalogue.main(entries)
    precondition(((SkiCatalogue.quota(110)-5)...32).contains(main.count) && Set(main.map(\.name)).count == main.count)
    precondition(main.allSatisfy { $0.named && (SkiCatalogue.iconic.contains($0.key) || SkiMedal.reference(for: $0.course.staged($0.course.best(.giant))).time*1.2 > 45) && ($0.powder ? $0.course.events == [.free] : $0.course.events.contains(.giant)) })
    if name == "Les Sybelles" {
        // Les Perrons ne sont jamais damés, Edelweiss si.
        precondition(main.first { $0.name == "Perrons Haut" }?.powder == true && main.first { $0.name == "Edelweiss" }?.powder == false)
    }
    if name.contains("Tignes") { precondition(main.contains { $0.name == "Face de Bellevarde" }) }
    if name == "Les Sybelles" { precondition(main.contains { $0.name == "Edelweiss" } && !main.contains { $0.name == "Grande Vadrouille" }) }
    for entry in entries {
        let c = entry.course
        precondition(c.length.isFinite && c.length > 0 && (c.powder || !c.gates.isEmpty))
        precondition(c.gates.last.map { $0.distance < c.length } ?? true)
        precondition(c.difficulty == entry.difficulty)
        precondition(Double(c.markerCount-1)*100 < c.length && Double(c.markerCount)*100 >= c.length)
        for i in c.gates.indices {
            precondition(abs(c.gates[i].offset)+c.gates[i].half < 0.96)
            if i > 0 {
                precondition(c.interval(before: i) > 15)
                precondition(c.gates[i-1].offset*c.gates[i].offset < 0)
            }
        }
        if c.name == "Edelweiss" && name == "Les Sybelles" {
            edelweiss += 1
            print("Edelweiss", c.gates.count, c.markerCount, c.difficulty, c.shortestInterval)
            precondition(c.difficulty == .intermediate && c.track.count >= 180)
            let mesh = SkiTerrain(c.track[0]).pisteCenters(c,base: c.track[0].alt)
            let start = Int((190*Double(mesh.count-1)/c.length).rounded())
            let delta = mesh[start+8]-mesh[start]
            let grade = -delta.y/hypot(delta.x,delta.z)
            let drop = mesh[0].y-mesh.last!.y
            print("Maillage Edelweiss",grade,drop)
            precondition((0.50...0.60).contains(grade) && abs(drop-329.5) < 1)
            // Le départ plat est sauté : la première porte vient vite.
            precondition((40...100).contains(c.gates[0].distance) && (17...26).contains(c.gates.count) && c.jumps >= 2 && c.markerCount == 10)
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
            controlTests(c)
            for fps in [30.0,60,120] {
                let wild = ride(fps) { r in
                    r.tuck = 1
                    if r.passed < c.gates.count { r.steer = r.steer(toward: c.gates[r.passed].offset) }
                }
                let safe = ride(fps) { $0.pilot(c,limit: 13) }
                let straight = ride(fps) { $0.steer = 0 }
                print("Géant",Int(fps),"schuss",wild.score,wild.total,"maîtrisé",safe.score,safe.total,"tout droit",straight.total)
                precondition(safe.clean && safe.finalTime(for:c) != nil)
                // Couper tout droit ne paie jamais. Rester en schuss dans les virages
                // est permis, sans battre nettement le temps de référence.
                precondition(wild.total > reference*0.93 && straight.total > reference*1.3)
            }
        }
    }
}

precondition(edelweiss == 1)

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

// Dameuse : vrai domaine, vrai relief, conduite complète d'un passage.
do {
    let map = try JSONDecoder().decode(ResortMap.self,from: Data(contentsOf: URL(fileURLWithPath: "Skiomigo/Pistes/resort-775634f8f5f5b072.json")))
    let plan = GroomPlan(map)!
    precondition(plan.runs.count > 200)
    // Un point de la ligne se retrouve à moins de 30 cm, à sa distance.
    let index = plan.runs.firstIndex { $0.name == "Edelweiss" && $0.length > 500 }!, run = plan.runs[index]
    for d in stride(from: Float(30),to: run.length-30,by: 50) {
        let (p,way) = run.at(d), off = p+SIMD2(-way.y,way.x)*3, near = plan.nearest(off)!
        precondition(near.distance < 3.3 && (near.run != index || abs(near.along-d) < 6 && near.side > 2))
    }
    for scene in GroomScene.allCases {
        let ground = GroomGround(plan,scene)
        // Pente sans cassure : deux pas voisins ne diffèrent presque pas.
        var rough: Float = 0
        for d in stride(from: Float(40),to: 400,by: 0.5) {
            let p = run.at(200).point+SIMD2(0.6,0.8)*(d-200), h = SIMD2<Float>(0.3,0.4)
            let a = ground.natural(p-h), b = ground.natural(p), c = ground.natural(p+h)
            rough = max(rough,abs(a-2*b+c))
        }
        precondition(rough < 0.03,"\(rough)")
        // Les bosses dépassent 50 cm entre creux et crête. La poudreuse est régulière.
        let heights = stride(from: Float(100),to: 200,by: 0.5).map { d in
            let (c,way) = run.at(d), p = c+SIMD2(-way.y,way.x)*sin(d)*6; return ground.raw(p,plan.nearest(p)) }
        let relief = heights.max()!-heights.min()!
        print("Dameuse",scene,"relief de la neige",relief,"m, cassure",rough)
        precondition(scene == .bumps ? relief > 0.5 && relief < 1.6 : relief < 0.35,"\(relief)")
        
        precondition(heights.min()! > 0,"\(heights.min()!)")

        let start = run.at(20)
        var shift = GroomShift(scene: scene,machine: Groomer(place: start.point,heading: atan2(start.way.x,-start.way.y)))
        // Un conducteur suit l'axe, à allure de travail.
        for _ in 0..<(60*60) {
            let m = shift.machine, near = plan.nearest(m.place)!, line = plan.runs[near.run]
            let goal = line.at(min(line.length,near.along+12)).point-m.place
            shift.machine.steer = max(-1,min(1,atan2(simd_dot(goal,m.right),simd_dot(goal,m.way))*2))
            shift.machine.lever = 0.7
            shift.update(1.0/60,ground: ground)
        }
        print("Dameuse",Int(shift.travelled),"m en 60 s,",Int(shift.groomed),"m²,",shift.marks.count,"repères")
        precondition((150...400).contains(shift.travelled) && shift.groomed > shift.travelled*4 && shift.groomed < shift.travelled*7.5)
        let behind = shift.machine.comb-shift.machine.way*6
        precondition(shift.field.value(behind) > 0.99 && abs(ground.surface(behind,shift.field)-ground.bench(behind,plan.nearest(behind))-GroomGround.packed) < 0.001)
        // La sauvegarde rend la même neige et le même avancement.
        let back = GroomShift(try JSONDecoder().decode(GroomShift.Save.self,from: JSONEncoder().encode(shift.save)))
        precondition(back.groomed == shift.groomed && back.marks.count == shift.marks.count)
        for m in shift.marks.dropLast(2) { precondition(back.field.value([m.x,m.z]) > 0.99) }
    }
    // Trop vite, la fraise ne finit pas. En montée raide, l'engin cale.
    var fast = Groomer(place: .zero,heading: 0); fast.speed = 7
    precondition(fast.quality < 0.6 && Groomer.limit(grade: 0.6,lever: 1,tiller: true) < 2.2 && Groomer.limit(grade: 0,lever: 0.7,tiller: true) < Groomer.best)
    // Un arbre arrête l'engin sans le traverser.
    let ground = GroomGround(plan,.powder)
    var m = Groomer(place: run.at(60).point,heading: 0); m.lever = 1
    let tree = m.place+m.way*12
    for _ in 0..<600 { m.update(1.0/60,ground: ground,obstacles: [[tree.x,tree.y,0.5]]); precondition(simd_distance(m.place,tree) > 3) }
    print("OK dameuse : plan, neige, damage, sauvegarde et obstacles")
}

// Revivre une descente : la trace GPS suivie en temps réel, sur la piste du plan.
do {
    let map = try JSONDecoder().decode(ResortMap.self,from: Data(contentsOf: URL(fileURLWithPath: "Skiomigo/Pistes/resort-775634f8f5f5b072.json")))
    let line = map.runs.filter { $0.n == "Edelweiss" }.max { $0.c.count < $1.c.count }!.coordinates
    // Skieur fictif : 12 m/s environ, virages de 5 m de large, GPS à 3 m près, et une pause.
    let east = 111320*cos(line[0].latitude * .pi/180), start = Date(timeIntervalSince1970: 1_770_000_000)
    var points = [TrackPoint](), truth = [SIMD2<Double>](), clock = 0.0, seed: UInt64 = 7
    func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 40)/Double(1 << 24)*2-1 }
    var at = 0, done = 0.0, walked = 0.0, paused = 0
    while at < line.count-1 {
        let a = line[at], b = line[at+1], dx = (b.longitude-a.longitude)*east, dy = (b.latitude-a.latitude)*110540, span = hypot(dx,dy)
        if done > span { done -= span; at += 1; continue }
        let way = SIMD2(dx,dy)/span, swing = 5*sin(walked*0.075)
        let p = SIMD2((a.longitude-line[0].longitude)*east,(a.latitude-line[0].latitude)*110540)+way*done+SIMD2(way.y,-way.x)*swing
        let resting = walked > 400 && paused < 20
        let speed = resting ? 0 : 12+3*sin(walked/120)
        truth.append(p)
        points.append(TrackPoint(time: start.addingTimeInterval(clock),lat: line[0].latitude+(p.y+noise()*2.5)/110540,
                                 lon: line[0].longitude+(p.x+noise()*2.5)/east,alt: 2000,speed: speed))
        clock += 1
        if resting { paused += 1 } else { done += speed; walked += speed }
    }
    let run = Segment(kind: .run,start: 0,end: points.count-1,duration: clock,movingTime: clock,distance: walked,vertical: 300,maxSpeed: 15)
    let began = Date()
    let relive = SkiRelive(points: points,run: run,map: map)!
    let cost = Date().timeIntervalSince(began)
    precondition(relive.title == "Edelweiss" && relive.course.difficulty == .intermediate && relive.course.gates.isEmpty)
    precondition(relive.duration < clock-15 && relive.duration > clock-22,"\(relive.duration) \(clock)")
    precondition(abs(relive.course.length-walked) < walked*0.05,"\(relive.course.length) \(walked)")
    var gaps = [Double](), previous = relive.state(at: 0), widest = 0.0, jerk = 0.0
    for k in 1...Int(relive.duration*30) {
        let s = relive.state(at: Double(k)/30)
        precondition(s.distance >= previous.distance && abs(s.lane) < 0.93 && s.date >= previous.date)
        // Le déplacement à l'écran suit la vitesse enregistrée, même à l'arrêt brutal de cet essai.
        jerk = max(jerk,(s.distance-previous.distance)*30-s.speed)
        precondition(abs(s.lane-previous.lane) < 0.05)
        widest = max(widest,abs(s.lane))
        let i = s.date.timeIntervalSince(start)
        if i+1 < Double(truth.count) {
            let real = truth[Int(i)]+(truth[Int(i)+1]-truth[Int(i)])*(i-floor(i))
            let a = relive.course.point(at: s.distance-3), b = relive.course.point(at: s.distance+3), c = relive.course.point(at: s.distance)
            let way = SIMD2(b.east-a.east,b.north-a.north), long = max(0.1,hypot(way.x,way.y)), right = SIMD2(way.y,-way.x)/long
            let origin = SIMD2((points[0].lon-line[0].longitude)*east,(points[0].lat-line[0].latitude)*110540)
            let here = origin+SIMD2(c.east,c.north)+right*s.lane*9
            gaps.append(hypot(here.x-real.x,here.y-real.y))
        }
        previous = s
    }
    gaps.sort()
    print("Revivre : écart médian",gaps[gaps.count/2],"m, 95 %",gaps[gaps.count*95/100],"m, à-coup",jerk,"m/s, virages",widest*9,"m, calcul",cost,"s")
    precondition(gaps[gaps.count/2] < 3 && gaps[gaps.count*95/100] < 5 && jerk < 7 && widest*9 > 3 && previous.distance > relive.course.length*0.97)
    let quick = relive.highlight(6)
    precondition(quick >= 0 && quick+6 <= relive.duration+0.01 && relive.state(at: quick+3).speed > 13)
    // Trous, trace trop courte et piste inconnue.
    precondition(SkiRelive(points: Array(points.prefix(5)),run: Segment(kind: .run,start: 0,end: 4,duration: 4,movingTime: 4,distance: 40,vertical: 9,maxSpeed: 12),map: map) == nil)
    precondition(SkiRelive(points: points,run: run,map: nil)?.title == "")
    let holed = Array(points[..<30])+Array(points[90...])
    let rest = SkiRelive(points: holed,run: Segment(kind: .run,start: 0,end: holed.count-1,duration: clock,movingTime: clock,distance: walked,vertical: 300,maxSpeed: 15),map: map)
    // Les 30 premiers relevés forment la plus longue partie continue.
    precondition(rest.map { abs($0.duration-29) < 0.5 } == true)
    print("OK revivre : vitesse, trajectoire, arrêts et trous")
}
