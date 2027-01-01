import SwiftUI

struct CoursePicker: View {
    @Environment(PisteStore.self) private var pistes
    @Environment(\.dismiss) private var dismiss
    var initial: Resort?
    var tapped: Piste?
    @State private var resort: Resort?
    @State private var search = ""
    @State private var entries: [SkiCatalogue.Entry]?
    @State private var game: SkiGameDay?

    var body: some View {
        NavigationStack {
            Group {
                if let resort {
                    if let entries {
                        List {
                            if let tapped, initial == resort, search.isEmpty,
                               let i = pistes.map(for: resort).runs.firstIndex(where: { $0.c == tapped.c }),
                               let selected = entries.first(where: { $0.sections.contains(i) }) {
                                Section { row(selected) } header: { Text("Carte") }
                            }
                            Section {
                                ForEach(entries.filter { search.isEmpty || $0.name.localizedStandardContains(search) }) { row($0) }
                            } footer: {
                                Text(verbatim: "© IGN · BD TOPO® · RGE ALTI® · Masque forêt 2021–2023 · Licence Ouverte 2.0\n\(Resort.attribution)\nMapzen Terrain Tiles · SRTM / NASA · Produced using Copernicus data and information funded by the European Union - EU-DEM layers.")
                            }
                        }
                    } else { ProgressView() }
                } else {
                    List {
                        Section {
                            ForEach(SkiCatalogue.featured, id: \.0) { id, label in
                                if let target = pistes.resorts.first(where: { $0.id == id }),
                                   search.isEmpty || label.localizedStandardContains(search) {
                                    Button { choose(target) } label: { Label(label, systemImage: "mountain.2.fill") }
                                }
                            }
                        }
                        if search.isEmpty {
                            Section("Grands domaines européens") {
                                ForEach(pistes.europe.prefix(15)) { r in areaRow(r) }
                            }
                        }
                        Section("Stations") {
                            ForEach(pistes.resorts.filter { search.isEmpty || $0.name.localizedStandardContains(search) || $0.countryName.localizedStandardContains(search) || $0.region.localizedStandardContains(search) }) { r in
                                areaRow(r)
                            }
                        }
                    }
                }
            }
            .navigationTitle(resort?.name ?? String(localized: "Jouer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if resort != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Stations", systemImage: "chevron.left") { search = ""; resort = nil; entries = nil }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Fermer") { dismiss() } }
            }
            .searchable(text: $search)
            .onAppear { if resort == nil { resort = initial } }
            .task(id: resort?.id) {
                guard let resort else { return }
                let map = pistes.map(for: resort)
                let rows = await Task.detached(priority: .userInitiated) {
                    SkiCatalogue.entries(map, heights: resort.offset != nil ? [] : SkiCatalogue.profiles[resort.id] ?? [])
                }.value
                if !Task.isCancelled { entries = rows }
            }
            .fullScreenCover(item: $game) { SkiGameView(day: $0) }
        }
    }

    private func areaRow(_ target: Resort) -> some View {
        Button { choose(target) } label: {
            VStack(alignment:.leading,spacing:3) {
                Text(target.name)
                Text(verbatim:target.locationLabel)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func choose(_ target: Resort) {
        search = ""
        entries = nil
        resort = target
    }

    private func row(_ entry: SkiCatalogue.Entry) -> some View {
        Button {
            game = SkiGameDay(course: entry.course)
        } label: {
            HStack {
                Circle().fill(Color(entry.difficulty.color)).frame(width: 12, height: 12)
                VStack(alignment: .leading) {
                    Text(entry.name).font(.headline)
                    let drop = entry.course.vertices.first!.altitude-entry.course.vertices.last!.altitude
                    Text(verbatim: "\(Format.meters(entry.course.length)) m  ·  ↓ \(Format.meters(max(0,drop))) m")
                        .foregroundStyle(.secondary).font(.subheadline)
                    if entry.estimated { Text("Relief estimé").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.accent)
            }
        }.buttonStyle(.plain)
    }
}
