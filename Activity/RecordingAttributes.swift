import ActivityKit
import Foundation

/// L'activité en direct affichée tant qu'une sortie est enregistrée.
/// Les textes arrivent déjà traduits : l'extension n'a rien à traduire.
struct RecordingAttributes: ActivityAttributes {
    /// Affiché quand l'appli ne donne plus de nouvelles.
    var interrupted: String?

    struct ContentState: Codable, Hashable {
        var title: String
        var speed: String
        var vertical: String
        var runs: Int
        var paused: Bool
        /// Départ décalé des pauses, pour le chronomètre.
        var timerStart: Date
    }
}
