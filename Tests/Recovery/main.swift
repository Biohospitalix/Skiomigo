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
