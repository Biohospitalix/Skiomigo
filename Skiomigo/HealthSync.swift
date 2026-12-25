import CoreLocation
import HealthKit
import WatchConnectivity

/// Apple Santé sur iPhone : lit le poids et enregistre les sorties comme entraînements.
/// Les sorties de la montre y sont déjà enregistrées par la montre elle-même.
enum HealthSync {
    private static let health = HKHealthStore()

    static var isEnabled: Bool { UserDefaults.standard.object(forKey: "health") as? Bool ?? true }

    static func requestAuthorization() async {
        guard isEnabled, HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [
            .workoutType(), HKSeriesType.workoutRoute(),
            HKQuantityType(.activeEnergyBurned), HKQuantityType(.distanceDownhillSnowSports),
        ]
        try? await health.requestAuthorization(toShare: share, read: [HKQuantityType(.bodyMass)])
        await readWeight()
    }

    /// Ouvre l'appli sur la montre pour qu'elle affiche la sortie lancée sur l'iPhone.
    static func openWatchApp() async {
        guard WCSession.isSupported(), WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .downhillSkiing
        configuration.locationType = .outdoor
        try? await health.startWatchApp(toHandle: configuration)
    }

    /// Dernier poids connu de Santé, utilisé pour estimer les calories.
    static func readWeight() async {
        guard isEnabled else { return }
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bodyMass))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let sample = try? await query.result(for: health).first else { return }
        UserDefaults.standard.set(sample.quantity.doubleValue(for: .gramUnit(with: .kilo)).rounded(), forKey: "weight")
    }

    static func save(_ session: SkiSession) async -> Bool {
        guard isEnabled, HKHealthStore.isHealthDataAvailable(),
              let first = session.points.first, let last = session.points.last else { return false }
        await requestAuthorization()
        guard health.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return false }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .downhillSkiing
        configuration.locationType = .outdoor
        let builder = HKWorkoutBuilder(healthStore: health, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: first.time)
            let samples = [
                (HKQuantityType(.activeEnergyBurned), HKQuantity(unit: .kilocalorie(), doubleValue: session.stats.calories)),
                (HKQuantityType(.distanceDownhillSnowSports), HKQuantity(unit: .meter(), doubleValue: session.stats.skiDistance)),
            ]
            .filter { health.authorizationStatus(for: $0.0) == .sharingAuthorized }
            .map { HKQuantitySample(type: $0.0, quantity: $0.1, start: first.time, end: last.time) }
            if !samples.isEmpty { try await builder.addSamples(samples) }
            try await builder.addMetadata([
                HKMetadataKeyExternalUUID: session.id.uuidString,
                HKMetadataKeyElevationDescended: HKQuantity(unit: .meter(), doubleValue: session.stats.verticalDrop),
            ])
            try await builder.endCollection(at: last.time)
            guard let workout = try await builder.finishWorkout() else { return false }
            await saveRoute(session, to: workout)
            return true
        } catch {
            builder.discardWorkout()
            return false
        }
    }

    /// Le tracé apparaît sur la carte dans l'appli Forme. Son échec n'annule pas l'entraînement.
    private static func saveRoute(_ session: SkiSession, to workout: HKWorkout) async {
        guard health.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized else { return }
        let builder = HKWorkoutRouteBuilder(healthStore: health, device: .local())
        let locations = session.points.map {
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon), altitude: $0.alt,
                       horizontalAccuracy: 10, verticalAccuracy: 10, course: -1, speed: $0.speed, timestamp: $0.time)
        }
        guard (try? await builder.insertRouteData(locations)) != nil else { return }
        _ = try? await builder.finishRoute(with: workout, metadata: nil)
    }
}

/// Fin d'une sortie enregistrée par l'iPhone, demandée ici ou depuis la montre.
enum PhoneRecording {
    @discardableResult static func stop(_ recorder: Recorder, _ store: SessionStore) -> Bool {
        guard let session = recorder.stop() else { return false }
        if HealthSync.isEnabled { sync(session, store) }
        return true
    }
    static func sync(_ session: SkiSession, _ store: SessionStore, manual: Bool = false) {
        guard session.savedToHealth != true, store.syncing.insert(session.id).inserted else { return }
        Task { @MainActor in
            defer { store.syncing.remove(session.id) }
            if await HealthSync.save(session) {
                store.update(session.id) { $0.savedToHealth = true }
            } else if manual { store.issue = String(localized: "Santé indisponible") }
        }
    }
}
