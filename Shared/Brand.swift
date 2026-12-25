import SwiftUI

enum Alpine {
    static let pine = Color(red: 0, green: 0.22, blue: 0.12)
    static let ink = Color(red: 0, green: 0.145, blue: 0.09)
    static let lime = Color(red: 0.885, green: 0.99, blue: 0.19)
    static let ivory = Color(red: 0.99, green: 0.98, blue: 0.92)

    static func clock(_ interval: TimeInterval) -> String {
        let t = max(0, Int(interval))
        return String(format: "%02d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
    }
}

struct Wordmark: View {
    var body: some View {
        HStack(spacing: 6) {
            Image("SkiomigoMark").resizable().scaledToFit().frame(width: 30, height: 23).accessibilityHidden(true)
            Text(verbatim: "Skiomigo").fontWeight(.black).italic().tracking(-0.9)
        }.fixedSize()
    }
}

struct Relief: View {
    var body: some View {
        Canvas { context, size in
            for i in 0..<32 {
                var path = Path()
                for j in 0...64 {
                    let x = Double(j) / 64
                    let y = Double(i) * 0.032 + sin(x * 5 + Double(i) * 0.12) * 0.075 + cos(x * 15 + Double(i) * 0.3) * 0.015
                    let p = CGPoint(x: x * size.width, y: y * size.height)
                    if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                context.stroke(path, with: .color(Alpine.lime.opacity(0.10)), lineWidth: 0.7)
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct ElevationLine: View {
    let values: [Double]
    var body: some View {
        Canvas { context, size in
            guard let low = values.min(), let high = values.max(), values.count > 1 else { return }
            var line = Path()
            var end = CGPoint.zero
            for (i, value) in values.enumerated() {
                let x = Double(i) / Double(values.count - 1)
                let y = (high - value) / max(1, high - low)
                end = CGPoint(x: 5 + x * (size.width - 10), y: 6 + y * (size.height - 12))
                if i == 0 { line.move(to: end) } else { line.addLine(to: end) }
            }
            context.stroke(line, with: .color(Alpine.lime), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: end.x - 4, y: end.y - 4, width: 8, height: 8)), with: .color(.white))
        }.accessibilityHidden(true)
    }
}

extension View {
    func recordingAlerts(_ store: SessionStore, retry: @escaping () -> Void) -> some View {
        alert("Skiomigo", isPresented: Binding(get: { store.issue != nil }, set: { if !$0 { store.issue = nil } })) {
            if store.pending != nil { Button("Réessayer") { retry() } }
            Button("OK", role: .cancel) {}
        } message: { Text(store.issue ?? "") }
    }
}
