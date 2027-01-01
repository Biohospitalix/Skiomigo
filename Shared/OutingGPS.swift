// Alpsmigo · core/outings/apple/OutingGPS.swift · modifier la source commune.
#if os(iOS) || os(watchOS)
import CoreLocation
import Foundation
import CoreMotion

/// No permission request or location update before the app explicitly starts.
final class OutingSensor {
    let sport: OutingSport
    let manager = CLLocationManager()
    private let altimeter = CMAltimeter()
    private var relativeAltitude: Double?
    private var gps = OutingGPS()

    init(sport: OutingSport) {
        self.sport = sport
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = sport == .motorcycling ? .automotiveNavigation : .fitness
        #if os(iOS)
        manager.pausesLocationUpdatesAutomatically = false
        #endif
    }

    func start(barometer: Bool = false) {
        gps = OutingGPS()
        relativeAltitude = nil
        manager.allowsBackgroundLocationUpdates = true
        #if os(iOS)
        manager.showsBackgroundLocationIndicator = true
        #endif
        manager.startUpdatingLocation()
        if barometer, CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                self?.relativeAltitude = data?.relativeAltitude.doubleValue
            }
        }
    }

    func stop(keepLocating: Bool = false) {
        manager.allowsBackgroundLocationUpdates = false
        if !keepLocating { manager.stopUpdatingLocation() }
        altimeter.stopRelativeAltitudeUpdates()
    }

    func sample(_ location: CLLocation, after previous: CLLocation?, previousAltitude: Double?) -> TrackPoint {
        TrackPoint(time: location.timestamp, lat: location.coordinate.latitude, lon: location.coordinate.longitude,
                   alt: gps.altitude(for: location, relativeAltitude: relativeAltitude, previous: previousAltitude),
                   speed: OutingGPS.speed(of: location, after: previous, sport: sport))
    }
}


struct OutingGPS {
    private var altitudeOffset: Double?

    static func accepts(_ value: CLLocation, sport: OutingSport, after previous: CLLocation? = nil) -> Bool {
        guard CLLocationCoordinate2DIsValid(value.coordinate),
              (0...(sport == .skiing ? 40.0 : 35.0)).contains(value.horizontalAccuracy) else { return false }
        let age = value.timestamp.timeIntervalSinceNow
        if sport == .skiing {
            guard age <= 5, value.altitude.isFinite else { return false }
        } else if abs(age) >= 20 { return false }
        guard let previous else { return true }
        return sport.accepts(value.timestamp.timeIntervalSince(previous.timestamp), meters: value.distance(from: previous))
    }

    /// Vitesse Doppler du GPS ; à défaut, calculée entre deux positions.
    static func speed(of location: CLLocation, after previous: CLLocation?, sport: OutingSport) -> Double {
        if (0...sport.maxSpeed).contains(location.speed), location.speedAccuracy >= 0, location.speedAccuracy < 5 {
            return location.speed
        }
        guard let previous else { return 0 }
        let dt = location.timestamp.timeIntervalSince(previous.timestamp)
        guard dt >= 0.5, dt < 10 else { return 0 }
        let moved = location.distance(from: previous)
        // Un déplacement inférieur à l'imprécision du GPS n'est pas un mouvement.
        // Au-delà de 160 km/h, c'est un saut de position, pas une vitesse.
        return moved > location.horizontalAccuracy / 2 && moved / dt < (sport == .skiing ? 45 : sport.maxSpeed) ? moved / dt : 0
    }

    /// Le baromètre est précis en relatif ; on le recale lentement sur le GPS.
    mutating func altitude(for location: CLLocation, relativeAltitude: Double?, previous: Double?) -> Double {
        let fallback = location.verticalAccuracy < 0 ? previous : location.altitude
        guard let relativeAltitude, relativeAltitude.isFinite else {
            return fallback ?? location.altitude
        }
        if location.verticalAccuracy > 0, location.verticalAccuracy < 30 {
            let measured = location.altitude - relativeAltitude
            altitudeOffset = altitudeOffset.map { $0 + (measured - $0) * 0.005 } ?? measured
        }
        return altitudeOffset.map { $0 + relativeAltitude } ?? fallback ?? location.altitude
    }

}

extension Track {
    @discardableResult
    mutating func record(_ location: CLLocation, sport: OutingSport, split: Bool) -> Bool {
        guard OutingGPS.accepts(location, sport: sport) else { return false }
        let count = fixes.count
        record(point: Point(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude),
               time: location.timestamp.timeIntervalSince1970,
               altitude: (0...25).contains(location.verticalAccuracy) ? location.altitude : nil,
               speed: location.speed >= 0 ? location.speed : nil, split: split, sport: sport)
        return fixes.count > count
    }
}
#endif
