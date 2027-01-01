// Alpsmigo · core/outings/apple/OutingTrack.swift · modifier la source commune.
import Foundation

enum OutingSport: CaseIterable {
    case skiing, motorcycling, cycling, hiking

    // Speeds are in m/s, distances in meters.
    var maxSpeed: Double {
        switch self {
        case .skiing: return 55
        case .motorcycling: return 100
        case .cycling: return 40
        case .hiking: return 12
        }
    }
    var movingSpeed: Double { self == .hiking ? 0.5 : 1 }
    var checkpointInterval: TimeInterval { self == .skiing ? 30 : 20 }

    func accepts(_ seconds: Double, meters: @autoclosure () -> Double) -> Bool {
        guard seconds.isFinite, seconds > 0 else { return false }
        if self == .skiing { return seconds >= 30 || meters() <= maxSpeed * seconds + 80 }
        return seconds > 30 || meters() < maxSpeed * seconds
    }
}

struct Point: Codable, Equatable {
  var latitude, longitude: Double
}

struct TrackPoint: Codable, Equatable {
    var time: Date
    var lat: Double
    var lon: Double
    /// Altitude en mètres (baromètre recalé sur le GPS quand disponible).
    var alt: Double
    /// Vitesse en m/s.
    var speed: Double

    func filtered(after last: TrackPoint?, sport: OutingSport) -> Self? {
        guard alt.isFinite, speed.isFinite, (-90...90).contains(lat), (-180...180).contains(lon),
              time.timeIntervalSinceReferenceDate.isFinite else { return nil }
        if let last, !sport.accepts(time.timeIntervalSince(last.time), meters: last.distance(to: self)) { return nil }
        var result = self
        if !(0...sport.maxSpeed).contains(speed) { result.speed = 0 }
        return result
    }

    func distance(to other: TrackPoint) -> Double {
        Geo.distance(lat, lon, other.lat, other.lon)
    }
}

enum Geo {
    static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let radians = Double.pi / 180
        let a = pow(sin((lat2 - lat1) * radians / 2), 2)
            + cos(lat1 * radians) * cos(lat2 * radians) * pow(sin((lon2 - lon1) * radians / 2), 2)
        return 12_742_000 * asin(sqrt(min(1, max(0, a))))
    }
}

struct Fix: Codable, Equatable {
  var point: Point
  var time: Double
  var altitude: Double?
  var speed: Double
  var km: Double
  var seconds: Double
  var split: Bool
}

struct Track: Codable, Equatable {
  var fixes: [Fix] = []
  var distance: Double { fixes.last?.km ?? 0 }
  var duration: Double { fixes.last?.seconds ?? 0 }
  var average: Double { duration > 0 ? distance * 3600 / duration : 0 }
  var peak: Double { fixes.lazy.map(\.speed).max() ?? 0 }
  var climb: Double {
    var base: Double?
    var result = 0.0
    for fix in fixes {
      if fix.split { base = nil }
      guard let h = fix.altitude else { continue }
      guard let last = base else {
        base = h
        continue
      }
      if abs(h - last) >= 8 {
        result += max(0, h - last)
        base = h
      }
    }
    return result
  }

  var valid: Bool {
    var previous: Fix?
    for f in fixes {
      guard (-90...90).contains(f.point.latitude), (-180...180).contains(f.point.longitude),
        f.time > (previous?.time ?? 0), f.seconds >= (previous?.seconds ?? 0),
        f.km >= (previous?.km ?? 0), (0...400).contains(f.speed)
      else { return false }
      previous = f
    }
    return true
  }

  mutating func record(point: Point, time: Double, altitude: Double?, speed: Double?, split: Bool, sport: OutingSport = .motorcycling) {
    guard time.isFinite, time > 0, (-90...90).contains(point.latitude),
          (-180...180).contains(point.longitude), altitude?.isFinite != false,
          speed?.isFinite != false else { return }
    var fix = Fix(
      point: point, time: time, altitude: altitude, speed: 0, km: distance, seconds: duration,
      split: true)
    if let last = fixes.last {
      let dt = time - last.time
      guard dt > 0 else { return }
      if !split && dt <= 30 {
        let metres = Geo.distance(last.point.latitude, last.point.longitude, point.latitude, point.longitude)
        guard sport.accepts(dt, meters: metres) else { return }
        fix.split = false
        let moving = (speed ?? metres / dt) >= sport.movingSpeed && metres >= 1
        if moving {
          fix.speed = min(sport.maxSpeed * 3.6, (speed ?? metres / dt) * 3.6)
          fix.km += metres / 1000
          fix.seconds += dt
        } else if dt < 10 && metres < 5 {
          return
        }
      }
    }
    fixes.append(fix)
  }

  func nearest(_ time: Double) -> Fix? {
    OutingReplay.nearest(fixes, at: time, timestamp: { $0.time }).map { fixes[$0] }
  }
}


/// Repère le dernier vrai déplacement : le GPS bouge un peu même à l'arrêt.
struct IdleDetector {
    private var anchor: (lat: Double, lon: Double, alt: Double)?
    private(set) var lastMovement: Date

    init(start: Date) { lastMovement = start }

    /// Vrai si cette position marque un déplacement.
    mutating func see(lat: Double, lon: Double, alt: Double, accuracy: Double, time: Date) -> Bool {
        guard let anchor else {
            self.anchor = (lat, lon, alt)
            return false
        }
        guard Geo.distance(anchor.lat, anchor.lon, lat, lon) > max(40, accuracy * 2)
                || abs(alt - anchor.alt) > 25 else { return false }
        self.anchor = (lat, lon, alt)
        lastMovement = time
        return true
    }
}

/// Moments où le skieur ne bougeait pas, pour les sauter quand on revit la journée.
enum Pauses {
    static func find(in points: [TrackPoint], minimum: TimeInterval = 45, radius: Double = 30) -> [ClosedRange<Date>] {
        var pauses: [ClosedRange<Date>] = []
        func add(_ from: Date, _ to: Date) {
            guard to.timeIntervalSince(from) >= minimum else { return }
            if let last = pauses.last, from.timeIntervalSince(last.upperBound) < 5 {
                pauses[pauses.count - 1] = last.lowerBound...to
            } else {
                pauses.append(from...to)
            }
        }
        var anchor = 0
        for i in points.indices.dropFirst() {
            let gap = points[i].time.timeIntervalSince(points[i - 1].time)
            if gap > 60 {
                // Rien d'enregistré : pause automatique ou application fermée.
                add(points[anchor].time, points[i].time)
                anchor = i
            } else if points[anchor].distance(to: points[i]) > radius {
                add(points[anchor].time, points[i - 1].time)
                anchor = i
            }
        }
        if let last = points.last, !points.isEmpty { add(points[anchor].time, last.time) }
        return pauses
    }
}

/// SI units. App-specific segment detectors only consume accepted samples.
struct OutingRecording {
    enum Result { case ignored, first, split, continued }
    let sport: OutingSport
    private(set) var points: [TrackPoint] = []
    private(set) var distances: [Double] = []
    private(set) var movingTimes: [Double] = []
    private(set) var speeds: [Double] = []
    private(set) var maxAltitude = -Double.greatestFiniteMagnitude
    private(set) var pausedTime: TimeInterval = 0
    private var windowStart = 0

    init(sport: OutingSport) { self.sport = sport }

    mutating func addPause(_ seconds: TimeInterval) {
        if seconds.isFinite { pausedTime += max(0, seconds) }
    }

    mutating func add(_ sample: TrackPoint) -> Result {
        guard let point = sample.filtered(after: points.last, sport: sport) else { return .ignored }
        let i = points.count
        points.append(point)
        maxAltitude = max(maxAltitude, point.alt)
        let dt = i > 0 ? point.time.timeIntervalSince(points[i - 1].time) : 0
        if i == 0 || dt > 30 {
            windowStart = i
            distances.append(distances.last ?? 0)
            movingTimes.append(movingTimes.last ?? 0)
            speeds.append(point.speed)
            return i == 0 ? .first : .split
        }
        let window = points[max(windowStart, i - 2)...i].map(\.speed).sorted()
        let speed = window.count < 3 ? window[0] : window[1]
        speeds.append(speed)
        let step = points[i - 1].distance(to: point)
        let moving = speed >= sport.movingSpeed && step / dt < (sport == .skiing ? 50 : sport.maxSpeed)
        distances.append(distances[i - 1] + (moving ? step : 0))
        movingTimes.append(movingTimes[i - 1] + (moving ? dt : 0))
        return .continued
    }
}
