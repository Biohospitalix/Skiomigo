import Foundation

enum Format {
    static func speed(_ metersPerSecond: Double) -> String {
        String(format: "%.0f", metersPerSecond * 3.6)
    }

    static func kilometers(_ meters: Double) -> String {
        (meters / 1000).formatted(.number.precision(.fractionLength(1)))
    }

    static func meters(_ meters: Double) -> String {
        meters.formatted(.number.precision(.fractionLength(0)))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return total >= 3600
            ? String(format: "%d h %02d", total / 3600, total / 60 % 60)
            : String(format: "%d min %02d", total / 60, total % 60)
    }
}
