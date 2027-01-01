import SwiftUI

struct ExplorationView: View {
    let resort: Resort
    let map: ResortMap
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var period = ExplorationPeriod.all
    @State private var result: Exploration?
    @State private var selected: Piste?
    @State private var expanded = false

    var body: some View {
        NavigationStack {
            VStack {
                Picker("Exploration", selection: $period) {
                    Text("Aujourd’hui").tag(ExplorationPeriod.today)
                    Text("Cette saison").tag(ExplorationPeriod.season)
                    Text("Toutes les saisons").tag(ExplorationPeriod.all)
                }.pickerStyle(.segmented).padding(.horizontal)
                if let result {
                    PisteMapView(map: map, mapID: result.id.uuidString, exploration: result,
                                 showsUser: false, highlight: selected) { point, radius in
                        selected = map.nearestRun(lat: point.latitude, lon: point.longitude, within: radius)
                    }
                    .frame(minHeight: 160, maxHeight: expanded ? .infinity : 260)
                    .overlay(alignment: .bottomTrailing) {
                        Button { expanded.toggle() } label: {
                            Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                .padding(12).background(.regularMaterial, in: .circle)
                        }.accessibilityLabel("Carte").padding(8)
                    }
                    if let selected, let trail = result.trails.first(where: { $0.key == TrailKey(selected.n) }) {
                        Text(verbatim: "\(trail.key.name) · \(trail.fraction.formatted(.percent.precision(.fractionLength(0...1))))").bold()
                    }
                    if !expanded { details(result) }
                } else {
                    Spacer()
                    ProgressView("Analyse des sorties…")
                    Spacer()
                }
            }
            .navigationTitle(resort.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fermer") { dismiss() } }
            .task(id: "\(period)-\(store.revision)") {
                result = nil
                selected = nil
                let entries = store.archiveEntries.filter { period.includes($0.date) }
                let task = Task.detached(priority: .userInitiated) { [resort, map] in
                    try Exploration.scan(resort: resort, map: map, entries: entries)
                }
                let value = await withTaskCancellationHandler { try? await task.value } onCancel: { task.cancel() }
                if !Task.isCancelled { result = value }
            }
        }
    }

    private func details(_ result: Exploration) -> some View {
        let runs = result.trails.filter { !$0.key.lift }
        let lifts = result.trails.filter { $0.key.lift }
        return List {
            Section {
                if result.unreadable > 0 { Label("Lecture impossible", systemImage: "exclamationmark.triangle") }
                if runs.isEmpty { Text("Aucune piste nommée") }
                if !runs.isEmpty {
                    let count = runs.filter { $0.status == .complete }.count
                    HStack {
                        Text("Pistes").font(.headline)
                        Spacer()
                        Text(verbatim: "\(count) / \(runs.count)").monospacedDigit()
                        Text(Double(count)/Double(runs.count), format: .percent.precision(.fractionLength(0...1))).font(.title2.bold())
                    }
                }
                ForEach(Difficulty.allCases, id: \.self) { difficulty in
                    let group = runs.filter { $0.difficulty == difficulty }
                    if !group.isEmpty { row(group, title: difficulty.label, color: Color(difficulty.color)) }
                }
                if !lifts.isEmpty { row(lifts, title: String(localized: "Remontées"), color: .purple) }
            } footer: {
                Text("Gris : à découvrir. Pointillés : passage partiel. Trait plein dès 80 % du tracé. Estimation GPS par nom, hors tronçons anonymes.")
            }
        }.listStyle(.plain)
    }

    private func row(_ trails: [Exploration.Trail], title: String, color: Color) -> some View {
        let count = trails.filter { $0.status == .complete }.count
        return DisclosureGroup {
            ForEach(trails, id: \.key) { trail in
                HStack {
                    Image(systemName: trail.status == .complete ? "checkmark.circle.fill" :
                          trail.status == .partial ? "circle.lefthalf.filled" : "circle")
                        .foregroundStyle(trail.status == .unknown ? Color.gray : color)
                    Text(trail.key.name)
                    Spacer()
                    Text(trail.fraction, format: .percent.precision(.fractionLength(0...1))).monospacedDigit()
                }
            }
        } label: {
            VStack {
                HStack {
                    Text(title)
                    Spacer()
                    Text(verbatim: "\(count) / \(trails.count)").monospacedDigit()
                }
                ProgressView(value: Double(count), total: Double(trails.count)).tint(color)
            }
        }
    }
}
