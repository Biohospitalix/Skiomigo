import Foundation
import HealthKit
import Observation
import WatchConnectivity
import WatchKit

/// Sur la montre : entraînement HealthKit (arrière-plan, pouls, calories),
/// enregistrement GPS autonome et envoi de la sortie à l'iPhone.
@Observable
final class WatchController: NSObject, HKLiveWorkoutBuilderDelegate, HKWorkoutSessionDelegate {
    let store: SessionStore
    let recorder: Recorder
    let link: LiveLink
    private(set) var starting = false
    private(set) var calories: Double = 0
    private(set) var heartRate: Double = 0

    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private var workout: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?

    override init() {
        let store = SessionStore()
        self.store = store
        recorder = Recorder(store: store)
        recorder.source = "Apple Watch"
        link = LiveLink(recorder: recorder)
        super.init()
        link.heartRate = { [weak self] in self?.heartRate ?? 0 }
        link.calories = { [weak self] in self?.calories ?? 0 }
        link.stopRecording = { [weak self] in self?.stop() ?? false }
        recorder.autoStop = { [weak self] in
            WKInterfaceDevice.current().play(.stop)
            self?.stop()
        }
        recorder.pauseChanged = { [weak self] paused in
            WKInterfaceDevice.current().play(paused ? .directionDown : .start)
            if paused { self?.workout?.pause() } else { self?.workout?.resume() }
        }
    }

    func start() {
        guard !starting, !recorder.isRecording, link.mirrored == nil, !recorder.authorizationDenied, !recorder.approximate, store.pending == nil else { return }
        starting = true
        (calories, heartRate) = (0, 0)
        recorder.requestAuthorization()
        let share: Set<HKSampleType> = [.workoutType()]
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        health.requestAuthorization(toShare: share, read: read) { _, _ in
            DispatchQueue.main.async { self.beginWorkout() }
        }
    }

    private func beginWorkout() {
        starting = false
        guard !recorder.authorizationDenied, !recorder.approximate, link.mirrored == nil else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .downhillSkiing
        configuration.locationType = .outdoor
        // Même si Santé refuse, on enregistre le GPS.
        do {
            let workout = try HKWorkoutSession(healthStore: health, configuration: configuration)
            let builder = workout.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: configuration)
            builder.delegate = self
            workout.delegate = self
            (self.workout, self.builder) = (workout, builder)
            let start = Date()
            workout.startActivity(with: start)
            builder.beginCollection(withStart: start) { [weak self] _, error in
                if let error { DispatchQueue.main.async { self?.store.issue = error.localizedDescription } }
            }
        } catch { store.issue = error.localizedDescription }
        recorder.start()
        link.publish()
        WKInterfaceDevice.current().play(.start)
    }

    @discardableResult func stop() -> Bool {
        guard recorder.isRecording else { return false }
        let session = recorder.stop(calories: calories)
        link.publish()
        workout?.end()
        let builder = builder
        let recordedID = (session ?? store.pending)?.id
        builder?.endCollection(withEnd: Date()) { [weak self] _, error in
            guard let id = recordedID else { builder?.discardWorkout(); return }
            if let error { DispatchQueue.main.async { self?.store.issue = error.localizedDescription }; return }
            builder?.finishWorkout { workout, error in
                DispatchQueue.main.async {
                    if let error { self?.store.issue = error.localizedDescription }
                    if workout != nil, let store = self?.store {
                        if store.pending?.id == id { store.pending?.savedToHealth = true }
                        else {
                            store.update(id) {
                                $0.savedToHealth = true
                                $0.awaitingPhone = true
                            }
                            self?.link.flush()
                        }
                    }
                }
            }
        }
        (workout, self.builder) = (nil, nil)
        link.flush()
        if session != nil { WKInterfaceDevice.current().play(.success) }
        return session != nil
    }

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let energy = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?
            .sumQuantity()?.doubleValue(for: .kilocalorie())
        let pulse = workoutBuilder.statistics(for: HKQuantityType(.heartRate))?
            .mostRecentQuantity()?.doubleValue(for: .count().unitDivided(by: .minute()))
        DispatchQueue.main.async {
            guard self.builder === workoutBuilder else { return }
            if let energy { self.calories = energy }
            if let pulse { self.heartRate = pulse }
        }
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {}
    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async { self.store.issue = error.localizedDescription }
    }
}
