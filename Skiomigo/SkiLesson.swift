import Foundation

/// Prise en main pendant une vraie descente. Chaque geste est validé par ce que
/// fait le skieur, pas par un minuteur ni par un bouton « suivant ».
struct SkiLesson: Equatable {
    enum Step: CaseIterable { case carve, schuss, skid, brake, trick }

    let steps: [Step]
    private(set) var index = 0
    /// Avancement du geste en cours, de 0 à 1.
    private(set) var progress = 0.0
    private var left = 0.0, right = 0.0
    private var jumps = 0
    // Courte pause pour lire la consigne suivante.
    private var rest = 0.0

    /// En Arcade, les lignes remplacent les virages : ni schuss ni dérapage.
    init(mode: SkiControls.Mode) {
        steps = mode == .lanes ? [.carve,.brake,.trick] : Step.allCases
    }
    var step: Step? { index < steps.count ? steps[index] : nil }
    var finished: Bool { step == nil }

    /// Une fois par image, après le moteur.
    mutating func watch(_ round: SkiRound,_ dt: Double) {
        rest = max(0,rest-dt)
        guard let step, rest == 0 else { jumps = round.jumps; return }
        let grounded = !round.airborne && round.fall == nil
        switch step {
        case .carve:
            // Un virage franc de chaque côté.
            if grounded, round.skid < 0.3, abs(round.steer) > 0.35 {
                if round.steer < 0 { left += dt } else { right += dt }
            }
            progress = (min(1,left/0.45)+min(1,right/0.45))/2
        case .schuss:
            if grounded, round.tuck > 0.9, abs(round.heading) > 0.05 { progress += dt/0.8 }
        case .skid:
            if grounded, round.skid > 0.5 { progress += dt/0.35 }
        case .brake:
            if grounded, round.brake > 0.5, round.skid < 0.35 { progress += dt/0.5 }
        case .trick:
            if round.jumps > jumps, let landing = round.landing, landing.spins+landing.flips > 0 { progress = 1 }
            jumps = round.jumps
        }
        if progress >= 1 { index += 1; progress = 0; rest = 0.9 }
    }
}
