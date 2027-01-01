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
    /// Position exacte refusée : les relevés, au kilomètre près, sont inutilisables.
    private(set) var approximate = false
    private(set) var isPaused = false

    /// Termine la sortie comme le bouton « Terminer » (chaque appareil a sa façon de le faire).
    @ObservationIgnored var autoStop: () -> Void = {}
    @ObservationIgnored var pauseChanged: (Bool) -> Void = { _ in }
    @ObservationIgnored private var idle = IdleDetector(start: .now)
    @ObservationIgnored private var pauseStart: Date?
    @ObservationIgnored private var idleTimer: Timer?

    @ObservationIgnored private var engine = SkiEngine()
    @ObservationIgnored private let sensor = OutingSensor(sport: .skiing)
    private var manager: CLLocationManager { sensor.manager }
    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private var relativeAltitude: Double?
    @ObservationIgnored private var altitudes = AltitudeFilter()
    @ObservationIgnored private var lastBackup = Date.distantPast
    @ObservationIgnored let store: SessionStore
    @ObservationIgnored var source = "iPhone"
    @ObservationIgnored private var viewers = 0

    private var recordingID = UUID()
    private(set) var signalLost = false
    func hasFix(at date: Date) -> Bool {
        guard !authorizationDenied, !signalLost, let location, abs(date.timeIntervalSince(location.timestamp)) < 12 else { return false }
        // Tant qu'aucun point n'est gardé, ne pas laisser croire que la sortie s'enregistre.
        return !isRecording || (altitude != nil && location.timestamp >= (startDate ?? date))
    }
    var points: [TrackPoint] { engine.points }

    init(store: SessionStore) {
        self.store = store
        super.init()
        manager.delegate = self
    }

    var locationAuthorized: Bool {
        manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse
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
        guard !isRecording, !authorizationDenied, !approximate, store.pending == nil else { return }
        recordingID = UUID()
        lastBackup = .distantPast
        requestAuthorization()
        engine = SkiEngine()
        let weight = UserDefaults.standard.double(forKey: "weight")
        engine.weight = weight > 0 ? weight : 75
        (relativeAltitude, altitudes) = (nil, AltitudeFilter())
        isRecording = true
        startDate = Date()
        idle = IdleDetector(start: Date())
        (isPaused, pauseStart) = (false, nil)
        // Même sans position (à l'intérieur), les arrêts automatiques doivent tomber.
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.checkIdle() }
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
        publish()
        // Le baromètre est lu ici : AltitudeFilter a besoin de sa valeur brute.
        sensor.start(barometer: false)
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
        sensor.stop(keepLocating: viewers > 0)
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
            guard OutingGPS.accepts(location, sport: .skiing, after: previous) else { continue }
            signalLost = false
            self.location = location
            guard isRecording, let startDate, location.timestamp >= startDate else { continue }
            guard let reading = altitudes.value(gps: location.altitude, accuracy: location.verticalAccuracy,
                                                relative: relativeAltitude, previous: engine.currentAltitude,
                                                waited: location.timestamp.timeIntervalSince(startDate)) else { continue }
            if reading.shift != 0 { engine.shiftAltitude(by: reading.shift) }
            let point = TrackPoint(
                time: location.timestamp,
                lat: location.coordinate.latitude,
                lon: location.coordinate.longitude,
                alt: reading.altitude,
                speed: OutingGPS.speed(of: location, after: previous, sport: .skiing))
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
        if Date().timeIntervalSince(lastBackup) > sensor.sport.checkpointInterval { checkpoint() }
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

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationDenied = manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted
        approximate = !authorizationDenied && manager.authorizationStatus != .notDetermined
            && manager.accuracyAuthorization == .reducedAccuracy
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { signalLost = true }
}
