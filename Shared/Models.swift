import Foundation

/// Météo résumée sur la durée d'une sortie (ou à l'instant présent).
struct Weather: Codable, Equatable {
    var temperature: Double
    var feelsLike: Double
    /// Code météo WMO.
    var code: Int
    var wind: Double
    var gusts: Double
    /// Neige tombée pendant les 24 h précédant la fin, en cm.
    var freshSnow: Double
    /// Épaisseur au sol estimée par le modèle, en cm.
    var snowDepth: Double
}

/// Une descente ou une remontée : indices dans la trace.
struct Segment: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case run, lift }
    var kind: Kind
    var start: Int
    var end: Int
    var duration: TimeInterval
    var movingTime: TimeInterval
    var distance: Double
    /// Différence d'altitude, toujours positive.
    var vertical: Double
    var maxSpeed: Double
    var id: Int { start }

    var averageSpeed: Double { movingTime > 0 ? distance / movingTime : 0 }
}

struct SessionStats: Codable, Equatable {
    var duration: TimeInterval = 0
    var movingTime: TimeInterval = 0
    var skiDistance: Double = 0
    var totalDistance: Double = 0
    var verticalDrop: Double = 0
    var ascent: Double = 0
    var maxSpeed: Double = 0
    var averageSpeed: Double = 0
    var maxAltitude: Double = 0
    var runCount = 0
    var liftCount = 0
    var calories: Double = 0
}

struct SkiSession: Codable, Identifiable {
    var id = UUID()
    var startDate: Date
    var source: String
    var points: [TrackPoint]
    var segments: [Segment]
    var stats: SessionStats
    var weather: Weather?
    var savedToHealth: Bool?
    var awaitingPhone: Bool?

    var runs: [Segment] { segments.filter { $0.kind == .run } }
}
