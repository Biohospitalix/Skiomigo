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
                    Label(state.title, systemImage: icon(state)).font(.headline)
                    Spacer()
                    timer(state).font(.headline).frame(maxWidth: 80, alignment: .trailing)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(state.speed).font(.system(size: 34, weight: .heavy, design: .rounded))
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
                    Text("\(state.speed) km/h").font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("↓ \(state.vertical) m").font(.title3).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Label(state.title, systemImage: icon(state))
                        Spacer()
                        Label("\(state.runs)", systemImage: "figure.skiing.downhill")
                        timer(state).frame(maxWidth: 70, alignment: .trailing)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: icon(state)).foregroundStyle(state.paused ? .yellow : lime)
            } compactTrailing: {
                Text(state.speed).monospacedDigit().foregroundStyle(lime)
            } minimal: {
                Image(systemName: icon(state)).foregroundStyle(state.paused ? .yellow : lime)
            }
        }
    }

    private var night: Color { Color(red: 0, green: 0.17, blue: 0.10) }
    private var lime: Color { Color(red: 0.885, green: 0.99, blue: 0.19) }

    private func icon(_ state: RecordingAttributes.ContentState) -> String {
        state.paused ? "pause.circle.fill" : "record.circle.fill"
    }

    @ViewBuilder private func timer(_ state: RecordingAttributes.ContentState) -> some View {
        if !state.paused {
            Text(state.timerStart, style: .timer).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }
}
