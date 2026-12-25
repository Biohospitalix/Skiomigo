import CoreLocation
import Observation
import UIKit

struct Resort: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let region: String
    let minLat, maxLat, minLon, maxLon: Double
    let runCount, liftCount: Int

    var latitude: Double { (minLat + maxLat) / 2 }
    var longitude: Double { (minLon + maxLon) / 2 }

    func distance(to coordinate: CLLocationCoordinate2D) -> Double {
        Geo.distance(latitude, longitude, coordinate.latitude, coordinate.longitude)
    }

    func contains(lat: Double, lon: Double, margin: Double = 0.01) -> Bool {
        lat >= minLat - margin && lat <= maxLat + margin && lon >= minLon - margin && lon <= maxLon + margin
    }
}

struct Piste: Codable {
    let n: String
    let d: String?
    let t: String?
    let c: [Double]

    var coordinates: [CLLocationCoordinate2D] {
        stride(from: 0, to: c.count - 1, by: 2).map { CLLocationCoordinate2D(latitude: c[$0], longitude: c[$0 + 1]) }
    }

    /// Distance en mètres entre un point et le tracé.
    func distance(lat: Double, lon: Double) -> Double {
        let scale = cos(lat * .pi / 180) * 111_320
        var best = Double.greatestFiniteMagnitude
        for i in stride(from: 0, to: c.count - 3, by: 2) {
            let ax = (c[i + 1] - lon) * scale, ay = (c[i] - lat) * 110_540
            let dx = (c[i + 3] - lon) * scale - ax, dy = (c[i + 2] - lat) * 110_540 - ay
            let norm = dx * dx + dy * dy
            let t = norm > 0 ? max(0, min(1, -(ax * dx + ay * dy) / norm)) : 0
            best = min(best, hypot(ax + t * dx, ay + t * dy))
        }
        return best
    }
}

struct ResortMap: Codable {
    let runs: [Piste]
    let lifts: [Piste]

    func nearestRun(lat: Double, lon: Double, within limit: Double) -> Piste? {
        var best: (Piste, Double)?
        for run in runs {
            let distance = run.distance(lat: lat, lon: lon)
            if distance <= limit, distance < (best?.1 ?? .greatestFiniteMagnitude) {
                best = (run, distance)
            }
        }
        return best?.0
    }
}

enum Difficulty: String, CaseIterable {
    case novice, easy, intermediate, advanced, other

    init(_ raw: String?) {
        switch raw {
        case "novice": self = .novice
        case "easy": self = .easy
        case "intermediate": self = .intermediate
        case "advanced", "expert": self = .advanced
        default: self = .other
        }
    }

    var color: UIColor {
        switch self {
        case .novice: .systemGreen
        case .easy: .systemBlue
        case .intermediate: .systemRed
        case .advanced: .label
        case .other: .systemOrange
        }
    }

    var label: String {
        switch self {
        case .novice: String(localized: "Verte")
        case .easy: String(localized: "Bleue")
        case .intermediate: String(localized: "Rouge")
        case .advanced: String(localized: "Noire")
        case .other: String(localized: "Hors classement")
        }
    }
}

/// Pistes embarquées dans l'appli (voir Tools/build_pistes.py).
@Observable
final class PisteStore {
    private struct Index: Codable {
        let generated: String
        let resorts: [Resort]
    }

    let resorts: [Resort]
    let generated: String
    @ObservationIgnored private var cache: [String: ResortMap] = [:]

    init() {
        let index = Self.load(Index.self, "resorts-index")
        resorts = index?.resorts ?? []
        generated = index?.generated ?? ""
    }

    func map(for resort: Resort) -> ResortMap {
        if let map = cache[resort.id] { return map }
        let map = Self.load(ResortMap.self, "resort-\(resort.id)") ?? ResortMap(runs: [], lifts: [])
        cache[resort.id] = map
        return map
    }

    func nearest(to coordinate: CLLocationCoordinate2D) -> Resort? {
        resorts.min { $0.distance(to: coordinate) < $1.distance(to: coordinate) }
    }

    /// Le plus grand domaine qui couvre la position.
    func resort(at coordinate: CLLocationCoordinate2D) -> Resort? {
        resorts.filter { $0.contains(lat: coordinate.latitude, lon: coordinate.longitude) }
            .max { $0.runCount < $1.runCount }
    }

    /// La station à montrer : celle par défaut si l'on y est (ou si l'on n'est nulle part),
    /// sinon celle où l'on se trouve.
    func automatic(at coordinate: CLLocationCoordinate2D?, current: String, preferred: String) -> Resort? {
        let favorite = resorts.first { $0.id == preferred }
        let shown = resorts.first { $0.id == current }
        guard let coordinate else { return favorite ?? shown }
        func inside(_ resort: Resort?) -> Bool {
            resort?.contains(lat: coordinate.latitude, lon: coordinate.longitude) ?? false
        }
        if inside(favorite) { return favorite }
        if inside(shown) { return shown }
        return resort(at: coordinate) ?? favorite ?? shown
    }

    /// À un croisement, éviter d'attribuer une photo à la mauvaise piste.
    func nameAtStop(lat: Double, lon: Double) -> String? {
        var distances: [String: Double] = [:]
        for resort in resorts where resort.contains(lat: lat, lon: lon) {
            for run in map(for: resort).runs {
                let distance = run.distance(lat: lat, lon: lon)
                guard distance <= 35 else { continue }
                let name = run.n.trimmingCharacters(in: .whitespacesAndNewlines)
                distances[name] = min(distances[name] ?? .infinity, distance)
            }
        }
        guard let nearest = distances.min(by: { $0.value < $1.value }),
              !nearest.key.isEmpty, nearest.value <= 25,
              !distances.contains(where: { $0.key != nearest.key && $0.value < nearest.value + 8 })
        else { return nil }
        return nearest.key
    }

    /// Nom et couleur de la piste la plus souvent suivie pendant une descente.
    func piste(for points: ArraySlice<TrackPoint>) -> Piste? {
        guard let middle = points.dropFirst(points.count / 2).first else { return nil }
        // Les domaines se chevauchent (station et grand domaine) : on prend le plus petit.
        let candidates = resorts
            .filter { $0.contains(lat: middle.lat, lon: middle.lon) }
            .sorted { $0.runCount < $1.runCount }
        let step = max(1, points.count / 15)
        for resort in candidates {
            let map = map(for: resort)
            var votes: [String: (piste: Piste, count: Int)] = [:]
            for point in stride(from: points.startIndex, to: points.endIndex, by: step).map({ points[$0] }) {
                if let run = map.nearestRun(lat: point.lat, lon: point.lon, within: 35), !run.n.isEmpty {
                    votes[run.n, default: (run, 0)].count += 1
                }
            }
            if let best = votes.values.max(by: { $0.count < $1.count }) { return best.piste }
        }
        return nil
    }

    private static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
