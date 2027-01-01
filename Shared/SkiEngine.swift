import Foundation

/// Découpe la trace en descentes et remontées et calcule les statistiques.
/// Logique pure (sans capteurs) pour pouvoir être testée.
struct SkiEngine {
    /// Variation d'altitude qui fait basculer entre descente et remontée.
    static let turnThreshold = 12.0
    /// En dessous, on ne compte pas une descente ou une remontée.
    static let minimumVertical = 25.0
    private var recording = OutingRecording(sport: .skiing)
    var points: [TrackPoint] { recording.points }
    private var closed: [Segment] = []
    private var phase: Segment.Kind?
    private var segmentStart = 0
    private var extremum = 0
    private var lowest = 0
    private var highest = 0

    var weight: Double = 75
    /// Temps passé en pause automatique, retiré de la durée.
    var pausedTime: TimeInterval { recording.pausedTime }
    mutating func addPause(_ duration: TimeInterval) { recording.addPause(duration) }

    var currentPhase: Segment.Kind? { phase }
    /// Vitesse filtrée du dernier point, en m/s.
    var currentSpeed: Double { recording.speeds.last ?? 0 }
    var currentAltitude: Double? { points.last?.alt }

    mutating func add(_ point: TrackPoint) {
        // Un pic GPS isolé peut créer une remontée puis une descente fictives.
        // Après une coupure, le nouveau bloc a sa propre altitude de référence.
        if let last = points.last {
            let dt = point.time.timeIntervalSince(last.time)
            if dt > 0, dt <= 30, abs(point.alt - last.alt) > 10 + 15 * dt { return }
        }
        switch recording.add(point) {
        case .ignored, .first: return
        case .split:
            if let phase { close(phase) }
            phase = nil
            let i = points.count - 1
            (lowest, highest, segmentStart, extremum) = (i, i, i, i)
        case .continued: updatePhase(points.count - 1)
        }
    }

    private mutating func updatePhase(_ i: Int) {
        let alt = points[i].alt
        switch phase {
        case nil:
            if alt < points[lowest].alt { lowest = i }
            if alt > points[highest].alt { highest = i }
            if alt - points[lowest].alt > Self.turnThreshold {
                (phase, segmentStart, extremum) = (.lift, lowest, i)
            } else if points[highest].alt - alt > Self.turnThreshold {
                (phase, segmentStart, extremum) = (.run, highest, i)
            }
        case .run:
            if alt <= points[extremum].alt {
                extremum = i
            } else if alt - points[extremum].alt > Self.turnThreshold {
                close(.run)
                (phase, segmentStart, extremum) = (.lift, extremum, i)
            }
        case .lift:
            if alt >= points[extremum].alt {
                extremum = i
            } else if points[extremum].alt - alt > Self.turnThreshold {
                close(.lift)
                (phase, segmentStart, extremum) = (.run, extremum, i)
            }
        }
    }

    private mutating func close(_ kind: Segment.Kind) {
        if let segment = segment(kind, from: segmentStart, to: extremum) {
            closed.append(segment)
        }
    }

    private func segment(_ kind: Segment.Kind, from start: Int, to end: Int) -> Segment? {
        guard end > start else { return nil }
        let change = points[end].alt - points[start].alt
        let vertical = kind == .lift ? change : -change
        guard vertical >= Self.minimumVertical else { return nil }
        return Segment(
            kind: kind, start: start, end: end,
            duration: points[end].time.timeIntervalSince(points[start].time),
            movingTime: recording.movingTimes[end] - recording.movingTimes[start],
            distance: recording.distances[end] - recording.distances[start],
            vertical: vertical,
            maxSpeed: recording.speeds[start...end].max() ?? 0)
    }

    /// Segments terminés plus le segment en cours.
    var segments: [Segment] {
        guard let phase, let open = segment(phase, from: segmentStart, to: extremum) else { return closed }
        return closed + [open]
    }

    var stats: SessionStats {
        var stats = SessionStats()
        guard let first = points.first, let last = points.last else { return stats }
        stats.duration = max(0, last.time.timeIntervalSince(first.time) - pausedTime)
        stats.totalDistance = recording.distances.last ?? 0
        stats.maxAltitude = recording.maxAltitude

        var liftTime = 0.0
        for segment in segments {
            switch segment.kind {
            case .run:
                stats.runCount += 1
                stats.skiDistance += segment.distance
                stats.verticalDrop += segment.vertical
                stats.movingTime += segment.movingTime
                stats.maxSpeed = max(stats.maxSpeed, segment.maxSpeed)
            case .lift:
                stats.liftCount += 1
                stats.ascent += segment.vertical
                liftTime += segment.duration
            }
        }
        stats.averageSpeed = stats.movingTime > 0 ? stats.skiDistance / stats.movingTime : 0

        // Estimation MET : ski alpin 6, remontée et attente 1,5 à 2.
        let rest = max(0, stats.duration - stats.movingTime - liftTime)
        stats.calories = weight * (6 * stats.movingTime + 1.5 * liftTime + 1.8 * rest) / 3600
        return stats
    }
}

extension SkiSession {
    /// Le Journal relit aussi les sorties antérieures au filtrage des sauts GPS.
    /// Filtrer uniquement la copie affichée. Les segments indexent ses points filtrés.
    func forJournal() -> SkiSession {
        guard points.count >= 2 else { return self }
        var engine = SkiEngine()
        for point in points { engine.add(point) }
        guard engine.points.count >= 2 else { return self }
        var result = self
        result.points = engine.points
        result.segments = engine.segments
        // Les pauses automatiques et les mesures de calories ne se déduisent pas du GPS.
        result.stats = engine.stats
        result.stats.duration = stats.duration
        result.stats.calories = stats.calories
        return result
    }
}
