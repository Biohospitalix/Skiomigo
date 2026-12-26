import CoreLocation
import CoreMotion
import Foundation
import Observation

/// Enregistre la sortie en cours à partir du GPS et du baromètre.
@Observable
final class Recorder: NSObject, CLLocationManagerDelegate {
    private(set) var isRecording = false
    private(set) var stats = SessionStats()
    private(set) var segments: [Segment] = []
    private(set) var speed: Double = 0
    private(set) var altitude: Double?
    private(set) var phase: Segment.Kind?
    private(set) var startDate: Date?
    private(set) var location: CLLocation?
    private(set) var authorizationDenied = false
    private(set) var isPaused = false

    /// Termine la sortie comme le bouton « Terminer » (chaque appareil a sa façon de le faire).
    @ObservationIgnored var autoStop: () -> Void = {}
    @ObservationIgnored var pauseChanged: (Bool) -> Void = { _ in }
    @ObservationIgnored private var idle = IdleDetector(start: .now)
    @ObservationIgnored private var pauseStart: Date?
    @ObservationIgnored private var idleTimer: Timer?

    @ObservationIgnored private var engine = SkiEngine()
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private var relativeAltitude: Double?
    @ObservationIgnored private var altitudeOffset: Double?
    @ObservationIgnored private var lastBackup = Date.distantPast
    @ObservationIgnored let store: SessionStore
    @ObservationIgnored var source = "iPhone"
    @ObservationIgnored private var viewers = 0

    private var recordingID = UUID()
    private(set) var signalLost = false
    func hasFix(at date: Date) -> Bool {
        guard !authorizationDenied, !signalLost, let location, abs(date.timeIntervalSince(location.timestamp)) < 12 else { return false }
        return !isRecording || location.timestamp >= (startDate ?? date)
    }
    var points: [TrackPoint] { engine.points }

    init(store: SessionStore) {
        self.store = store
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .fitness
        #if os(iOS)
        manager.pausesLocationUpdatesAutomatically = false
        #endif
    }

    func requestAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    /// Position affichée à l'écran (carte, météo), hors enregistrement.
    func startLocating() {
        viewers += 1
        requestAuthorization()
        manager.startUpdatingLocation()
    }

    func stopLocating() {
        viewers = max(0, viewers - 1)
        if viewers == 0, !isRecording { manager.stopUpdatingLocation() }
    }

    func start() {
        guard !isRecording, !authorizationDenied, store.pending == nil else { return }
        recordingID = UUID()
        lastBackup = .distantPast
        requestAuthorization()
        engine = SkiEngine()
        let weight = UserDefaults.standard.double(forKey: "weight")
        engine.weight = weight > 0 ? weight : 75
        (relativeAltitude, altitudeOffset) = (nil, nil)
        isRecording = true
        startDate = Date()
        idle = IdleDetector(start: Date())
        (isPaused, pauseStart) = (false, nil)
        // Même sans position (à l'intérieur), les arrêts automatiques doivent tomber.
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.checkIdle() }
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
        publish()
        manager.allowsBackgroundLocationUpdates = true
        #if os(iOS)
        manager.showsBackgroundLocationIndicator = true
        #endif
        manager.startUpdatingLocation()
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                self?.relativeAltitude = data?.relativeAltitude.doubleValue
            }
        }
    }

    /// Termine et sauvegarde la sortie. Renvoie nil s'il n'y a rien à garder.
    @discardableResult
    func stop(calories: Double? = nil) -> SkiSession? {
        guard isRecording else { return nil }
        idleTimer?.invalidate()
        idleTimer = nil
        isRecording = false
        manager.allowsBackgroundLocationUpdates = false
        if viewers == 0 { manager.stopUpdatingLocation() }
        altimeter.stopRelativeAltitudeUpdates()
        speed = 0
        phase = nil
        let ended = currentSession()
        (isPaused, pauseStart) = (false, nil)
        guard var session = ended else {
            store.issue = String(localized: "Aucune trace GPS enregistrée")
            return nil
        }
        if let calories, calories > 0 { session.stats.calories = calories }
        stats = session.stats
        return store.finish(session) ? session : nil
    }

    private func currentSession() -> SkiSession? {
        guard let startDate, engine.points.count > 1, let last = engine.points.last else { return nil }
        var stats = engine.stats
        // La pause en cours ne compte pas dans la durée.
        if let pauseStart { stats.duration = max(0, stats.duration - max(0, last.time.timeIntervalSince(pauseStart))) }
        return SkiSession(id: recordingID, startDate: startDate, source: source, points: engine.points,
                          segments: engine.segments, stats: stats, awaitingPhone: source == "Apple Watch")
    }

    private func publish() {
        stats = engine.stats
        if let pauseStart, let last = engine.points.last { stats.duration = max(0, stats.duration - max(0, last.time.timeIntervalSince(pauseStart))) }
        segments = engine.segments
        speed = isPaused ? 0 : engine.currentSpeed
        altitude = engine.currentAltitude
        phase = engine.currentPhase
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for location in locations {
            let previous = self.location
            guard (0...40).contains(location.horizontalAccuracy), CLLocationCoordinate2DIsValid(location.coordinate),
                  location.timestamp.timeIntervalSinceNow <= 5, location.altitude.isFinite else { continue }
            if let previous {
                let dt = location.timestamp.timeIntervalSince(previous.timestamp)
                guard dt > 0, dt >= 30 || location.distance(from: previous) <= 55 * dt + 80 else { continue }
            }
            signalLost = false
            self.location = location
            guard isRecording, let startDate, location.timestamp >= startDate else { continue }
            // Ne pas initialiser le dénivelé avec une altitude GPS indisponible.
            guard engine.currentAltitude != nil || (0...30).contains(location.verticalAccuracy) else { continue }
            let point = TrackPoint(
                time: location.timestamp,
                lat: location.coordinate.latitude,
                lon: location.coordinate.longitude,
                alt: altitude(for: location),
                speed: speed(of: location, after: previous))
            let moved = idle.see(lat: point.lat, lon: point.lon, alt: point.alt,
                                 accuracy: location.horizontalAccuracy, time: point.time)
            if isPaused {
                guard moved, let pauseStart else { continue }
                engine.addPause(point.time.timeIntervalSince(pauseStart))
                (isPaused, self.pauseStart) = (false, nil)
                pauseChanged(false)
            }
            engine.add(point)
        }
        guard isRecording else { return }
        checkIdle()
        guard isRecording else { return }
        publish()
        // Copie de secours : une sortie n'est pas perdue si l'appli est fermée.
        if Date().timeIntervalSince(lastBackup) > 30 { checkpoint() }
    }

    func checkpoint() {
        guard isRecording, let session = currentSession() else { return }
        lastBackup = Date()
        store.backup(session)
    }

    private func checkIdle() {
        guard isRecording else { return }
        let now = Date()
        let still = now.timeIntervalSince(idle.lastMovement)
        let settings = IdleSettings.current
        if settings.shouldStop(idle: still, at: now) {
            autoStop()
        } else if !isPaused, settings.shouldPause(idle: still) {
            (isPaused, pauseStart) = (true, idle.lastMovement)
            publish()
            checkpoint()
            pauseChanged(true)
        }
    }

    /// Vitesse Doppler du GPS ; à défaut, calculée entre deux positions.
    private func speed(of location: CLLocation, after previous: CLLocation?) -> Double {
        if (0...55).contains(location.speed), location.speedAccuracy >= 0, location.speedAccuracy < 5 {
            return location.speed
        }
        guard let previous else { return 0 }
        let dt = location.timestamp.timeIntervalSince(previous.timestamp)
        guard dt >= 0.5, dt < 10 else { return 0 }
        let moved = location.distance(from: previous)
        // Un déplacement inférieur à l'imprécision du GPS n'est pas un mouvement.
        // Au-delà de 160 km/h, c'est un saut de position, pas une vitesse.
        return moved > location.horizontalAccuracy / 2 && moved / dt < 45 ? moved / dt : 0
    }

    /// Le baromètre est précis en relatif ; on le recale lentement sur le GPS.
    private func altitude(for location: CLLocation) -> Double {
        let fallback = location.verticalAccuracy < 0 ? engine.currentAltitude : location.altitude
        guard let relativeAltitude, relativeAltitude.isFinite else {
            return fallback ?? location.altitude
        }
        if location.verticalAccuracy > 0, location.verticalAccuracy < 30 {
            let measured = location.altitude - relativeAltitude
            altitudeOffset = altitudeOffset.map { $0 + (measured - $0) * 0.005 } ?? measured
        }
        return altitudeOffset.map { $0 + relativeAltitude } ?? fallback ?? location.altitude
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationDenied = manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { signalLost = true }
}
