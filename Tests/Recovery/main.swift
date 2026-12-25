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
print("OK recouvrement partiel")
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
let scored = StoryTiming.automatic(scores: (0..<80).map { $0 % 5 == 4 ? 4 : 0 })
precondition(scored == Array(stride(from: 4, to: 80, by: 5)))
precondition(StoryTiming.automatic(scores: []).isEmpty)
print("OK sélection automatique des favoris par tranche")
