import CoreLocation
import Foundation

struct LiftFacts: Decodable, Sendable {
    let way, occupancy, capacity, duration, vehicles, length, rise: Int?
    let ends: [Int]?
    let detachable, heating, bubble: Bool?
    struct Cairn: Decodable, Sendable {
        let category, station: String
        let bottom, top, length: Int?
        let speed, downSpeed, up, down: Double?
        let season, motor: String?
        let night, difficult: Bool?
    }
    let cairn: Cairn?
    let installed, stationLink, related: String?
    let maker, start, `operator`, report, source, refFRCAIRN, flow: String?

    static func load() async throws -> [String: LiftFacts] {
        try await catalogue.value
    }

    private static let catalogue = Task.detached(priority: .userInitiated) {
        guard let url = Bundle.main.url(forResource: "lift-facts", withExtension: "json")
        else { throw CocoaError(.fileNoSuchFile) }
        return try JSONDecoder().decode([String: LiftFacts].self, from: Data(contentsOf: url))
    }
}

extension Piste {
    var liftKey: String {
        let ends = (c.prefix(2) + c.suffix(2)).map { String(Int(($0 * 100_000).rounded())) }
        return ([t ?? ""] + ends).joined(separator: ":")
    }

    var mapLength: Int {
        let points = coordinates
        return Int(zip(points, points.dropFirst()).reduce(0.0) { total, pair in
            total + Geo.distance(pair.0.latitude, pair.0.longitude, pair.1.latitude, pair.1.longitude)
        }.rounded())
    }
}

extension ResortMap {
    func closestLift(to point: CLLocationCoordinate2D, closerThan runDistance: Double) -> Int? {
        var limit = min(20, runDistance)
        var match: Int?
        for index in lifts.indices {
            let distance = lifts[index].distance(lat: point.latitude, lon: point.longitude)
            if distance < limit {
                match = index
                limit = distance
            }
        }
        return match
    }
}
