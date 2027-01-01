// From repository root: swiftc Shared/{OutingTrack,OutingReplay}.swift Skiomigo/{PisteStore,LiftFacts}.swift Tests/Lifts/main.swift -o /tmp/test-lifts && /tmp/test-lifts
import Foundation

func decode<T: Decodable>(_ path: String) throws -> T {
    try JSONDecoder().decode(T.self, from: Data(contentsOf: URL(fileURLWithPath: "Skiomigo/" + path)))
}

let facts: [String: LiftFacts] = try decode("lift-facts.json")
let sybelles: ResortMap = try decode("Pistes/resort-775634f8f5f5b072.json")
let gaston = sybelles.lifts.firstIndex { $0.n == "Gaston Express" }!
let line = sybelles.lifts[gaston]
let info = facts[line.liftKey]!
precondition(info.maker == "Bartholet" && info.occupancy == 6 && info.rise == 198)
precondition((1100...1300).contains(line.mapLength))
precondition(sybelles.closestLift(to: line.coordinates[0], closerThan: 30) == gaston)
precondition(sybelles.closestLift(to: line.coordinates[0], closerThan: 0) == nil)
let bobby = sybelles.lifts.filter { $0.n == "Bobby" }
precondition(bobby.count == 2 && bobby.compactMap { facts[$0.liftKey]?.report }.count == 1)

var keys = Set<String>()
let europe: [Resort] = try decode("europe-index.json")
for resort in europe {
    keys.formUnion(EuropePistes.plan(resort)!.lifts.map(\.liftKey))
}
for file in try FileManager.default.contentsOfDirectory(atPath: "Skiomigo/Pistes")
where file.hasPrefix("resort-") && file.hasSuffix(".json") {
    let plan: ResortMap = try decode("Pistes/" + file)
    keys.formUnion(plan.lifts.map(\.liftKey))
}
let matched = keys.intersection(facts.keys)
precondition(matched.count * 100 >= keys.count * 95)
print("OK: \(matched.count)/\(keys.count) distinct mapped lift lines, \(Set(facts.values.compactMap(\.report)).count) reports")

let official = facts.values.filter { $0.cairn != nil }
precondition(Set(official.compactMap(\.refFRCAIRN)).count > 2500)
precondition(Set(official.compactMap(\.report)).count > 1500)
precondition(info.report?.contains("gaston-express") == true && info.installed == "2020")
let moulin = facts.values.first { $0.refFRCAIRN == "737567" }!
precondition(moulin.cairn?.bottom == 1499 && moulin.cairn?.top == 2190)
precondition(moulin.cairn?.speed == 5 && moulin.cairn?.up == 1600 && moulin.cairn?.down == 800)
let rouet = facts.values.first { $0.refFRCAIRN == "737318" }!
precondition(rouet.cairn?.bottom == nil && rouet.ends != nil)
for item in official {
    if let bottom = item.cairn?.bottom { precondition(bottom < (item.cairn?.top ?? 0)) }
    if let report = item.report {
        precondition(item.stationLink != nil && report != item.related)
        precondition(report.range(of: "^[a-z0-9-]+-[0-9]+$", options: .regularExpression) != nil)
    }
}
print("OK CAIRN", official.count)
