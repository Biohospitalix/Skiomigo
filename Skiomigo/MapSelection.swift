import SwiftUI
import CoreLocation

struct MapFeature: Identifiable {
    let path: Piste
    let index: Int
    let lift: Bool
    var id: String { "\(lift)-\(index)" }
    var name: String {
        if lift { return path.liftTitle }
        return path.n.isEmpty ? String(localized: "Piste sans nom") : path.n
    }
    var kind: String { lift ? path.liftTypeName : Difficulty(path.d).label }
    var symbol: String { lift ? "cablecar" : "figure.skiing.downhill" }
    var color: Color { lift ? Theme.accent : Color(Difficulty(path.d).color) }
    static func contents(_ plan: ResortMap) -> [Self] {
        plan.runs.enumerated().map { Self(path: $0.element, index: $0.offset, lift: false) } +
        plan.lifts.enumerated().map { Self(path: $0.element, index: $0.offset, lift: true) }
    }

    static func near(_ point: CLLocationCoordinate2D, radius: Double, plan: ResortMap) -> [Self] {
        let candidates = contents(plan).compactMap { item -> (Self, Double)? in
            let d = item.path.distance(lat: point.latitude, lon: point.longitude)
            guard d <= radius else { return nil }
            // Aux croisements, un raccord sans nom ne doit pas masquer une
            // remontée. Conserver tous les autres tracés dans le menu.
            let penalty = item.path.n.isEmpty ? min(6, radius * 0.25) : 0
            return (item, d + penalty)
        }.sorted { $0.1 < $1.1 }
        var seen = Set<String>()
        return candidates.map(\.0).filter { item in
            item.path.n.isEmpty || seen.insert("\(item.lift)-\(item.path.n)").inserted
        }
    }
}

struct PlanDirectory: View {
    @Environment(\.dismiss) private var dismiss
    let plan: ResortMap
    @State private var features: [MapFeature] = []
    let select: (MapFeature) -> Void
    @State private var search = ""
    @State private var filter = 0

    var body: some View {
        let terms = ResortSearch.normalize(search).split(separator: " ").map(String.init)
        let items = features.filter { feature in
            guard filter == 0 || feature.lift == (filter == 2) else { return false }
            if terms.isEmpty { return true }
            let key = ResortSearch.normalize(feature.name + " " + feature.kind)
            return terms.allSatisfy { key.contains($0) }
        }
        NavigationStack {
            List {
                Picker("Plan", selection: $filter) {
                    Text("Tout").tag(0)
                    Text("Pistes").tag(1)
                    Text("Remontées").tag(2)
                }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if items.isEmpty { ContentUnavailableView.search(text: search) }
                ForEach(items) { item in
                    Button { select(item); dismiss() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.symbol).frame(width: 32).foregroundStyle(item.color)
                            VStack(alignment: .leading) {
                                Text(item.name).font(.headline)
                                Text(item.kind).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "scope").foregroundStyle(Theme.accent)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.snowBackground()
            .navigationTitle("Pistes et remontées").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pistes et remontées")
            .toolbar { Button("Fermer") { dismiss() } }
            .task {
                var names = Set<String>()
                features = MapFeature.contents(plan).filter { feature in
                    !feature.path.n.isEmpty && (feature.lift || names.insert(feature.name + feature.kind).inserted)
                }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }
        }
    }
}

struct MapFeatureCard: View {
    let item: MapFeature
    let nearby: [MapFeature]
    let select: (MapFeature) -> Void
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: item.symbol).font(.title2).foregroundStyle(item.color)
                    .frame(width: 42, height: 44).background(item.color.opacity(0.10), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name).font(.headline).lineLimit(2)
                    HStack(spacing: 6) {
                        Text(item.kind)
                        Text(verbatim: "·")
                        if !item.lift { Text("Tronçon").foregroundStyle(.secondary) }
                        Text(verbatim: "\(Format.meters(Double(item.path.mapLength))) m")
                    }.font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 42,height: 44) }
                    .foregroundStyle(.secondary).accessibilityLabel("Fermer")
            }
            HStack {
                Button { select(item) } label: {
                    Image(systemName: "scope").frame(width: 44, height: 44)
                        .background(Theme.accent.opacity(0.09), in: .circle)
                }.accessibilityLabel("Recentrer")
                if nearby.count > 1 {
                    Menu {
                        ForEach(nearby) { option in
                            Button { select(option) } label: {
                                Label(option.name + " · " + option.kind, systemImage: option.symbol)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "square.stack.3d.up")
                            Text(verbatim: String(nearby.count))
                            Image(systemName: "chevron.down").font(.caption2.bold())
                        }.frame(minHeight: 44).accessibilityLabel("À proximité")
                    }.foregroundStyle(Theme.accent)
                }
                Spacer(minLength: 0)
                Button(action: open) {
                    Label(item.lift ? String(localized: "Voir la fiche") : String(localized: "Jouer"),
                          systemImage: item.lift ? "info.circle" : "gamecontroller.fill")
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .foregroundStyle(Alpine.ink).background(Alpine.lime, in: .capsule)
                }
            }.font(.subheadline.bold()).minimumScaleFactor(0.75)
        }.padding(14).frame(maxWidth: 480)
            .background(.regularMaterial, in: .rect(cornerRadius: 22))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
}
