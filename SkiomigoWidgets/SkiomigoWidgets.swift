import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SkiomigoWidgets: WidgetBundle {
    var body: some Widget { RecordingWidget() }
}

struct RecordingWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingAttributes.self) { context in
            let state = context.state
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(title(context), systemImage: icon(context)).font(.headline)
                    Spacer()
                    timer(context).font(.headline).frame(maxWidth: 80, alignment: .trailing)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(speed(context)).font(.system(size: 34, weight: .heavy, design: .rounded))
                    Text("km/h").font(.caption)
                    Spacer()
                    Label("\(state.runs)", systemImage: "figure.skiing.downhill")
                    Text("↓ \(state.vertical) m")
                }
                .monospacedDigit()
            }
            .padding()
            .foregroundStyle(.white)
            .activityBackgroundTint(night.opacity(0.92))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("\(speed(context)) km/h").font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("↓ \(state.vertical) m").font(.title3).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Label(title(context), systemImage: icon(context))
                        Spacer()
                        Label("\(state.runs)", systemImage: "figure.skiing.downhill")
                        timer(context).frame(maxWidth: 70, alignment: .trailing)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: icon(context)).foregroundStyle(color(context))
            } compactTrailing: {
                Text(speed(context)).monospacedDigit().foregroundStyle(color(context))
            } minimal: {
                Image(systemName: icon(context)).foregroundStyle(color(context))
            }
        }
    }

    private var night: Color { Color(red: 0, green: 0.17, blue: 0.10) }
    private var lime: Color { Color(red: 0.885, green: 0.99, blue: 0.19) }

    private typealias Context = ActivityViewContext<RecordingAttributes>

    /// Donnée périmée : l'appli a été fermée ou la montre ne répond plus.
    private func title(_ context: Context) -> String {
        context.isStale ? context.attributes.interrupted ?? context.state.title : context.state.title
    }

    private func speed(_ context: Context) -> String { context.isStale ? "–" : context.state.speed }

    private func color(_ context: Context) -> Color {
        context.isStale ? .orange : context.state.paused ? .yellow : lime
    }

    private func icon(_ context: Context) -> String {
        context.isStale ? "exclamationmark.circle.fill" : context.state.paused ? "pause.circle.fill" : "record.circle.fill"
    }

    @ViewBuilder private func timer(_ context: Context) -> some View {
        if !context.state.paused, !context.isStale {
            Text(context.state.timerStart, style: .timer).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }
}
