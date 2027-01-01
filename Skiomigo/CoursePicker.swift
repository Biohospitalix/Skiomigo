import SwiftUI

struct CoursePicker: View {
    @Environment(PisteStore.self) private var pistes
    @Environment(\.dismiss) private var dismiss
    var initial: Resort?
    var tapped: Piste?
    var standalone = false
    @State private var initialized = false
    @AppStorage("resort") private var selectedID = ""
    @State private var resort: Resort?
    @State private var search = ""
    @State private var areaQuery = ""
    @State private var country = ""
    @State private var level: Difficulty?
    @AppStorage("defaultResort") private var favorite = ""
    // Toutes les pistes, pour retrouver celle touchée sur la carte. La liste
    // ne montre que les principales.
    @State private var entries: [SkiCatalogue.Entry]?
    @State private var main = [SkiCatalogue.Entry]()
    @State private var game: SkiGameDay?
    @State private var job: GroomJob?

    var body: some View {
        NavigationStack {
            Group {
                if let resort {
                    if let entries {
                        courses(resort, entries)
                    } else {
                        VStack(spacing: 24) {
                            Button(action: showStations) { GameBanner(station: resort.name, switching: true) }
                                .buttonStyle(.plain)
                            ProgressView("Pistes")
                            Spacer()
                        }.padding().background(Theme.snow)
                    }
                } else {
                    ResortBrowser(query: $areaQuery, country: $country, favorite: $favorite, select: choose) {
                        if let suggested = initial ?? pistes.resorts.first(where: { $0.id == "775634f8f5f5b072" }) {
                            Button { choose(suggested) } label: {
                                GameBanner(station: suggested.name)
                            }.buttonStyle(.plain).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                        }
                    }
                }
            }
            .navigationTitle(resort == nil ? String(localized: "Jouer") : String(localized: "Choisir une piste"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if resort != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Stations", systemImage: "chevron.left", action: showStations)
                    }
                }
                if !standalone {
                    ToolbarItem(placement: .topBarTrailing) { Button("Fermer") { dismiss() } }
                }
            }
            .onAppear {
                if !initialized { resort = initial; initialized = true }
            }
            .onChange(of: initial?.id) {
                if standalone && resort?.id != initial?.id { search = ""; level = nil; entries = nil; resort = initial }
            }
            .task(id: resort?.id) {
                guard let resort else { return }
                let map = pistes.map(for: resort)
                let rows = await Task.detached(priority: .userInitiated) {
                    let all = SkiCatalogue.entries(map, heights: resort.offset != nil ? [] : SkiCatalogue.profiles[resort.id] ?? [])
                    return (all,SkiCatalogue.main(all))
                }.value
                if !Task.isCancelled { main = rows.1; entries = rows.0 }
            }
            .fullScreenCover(item: $game) { SkiGameView(day: $0) }
            .fullScreenCover(item: $job) { GroomView(job: $0) }
        }
    }

    private func showStations() {
        search = ""
        level = nil
        resort = nil
        entries = nil
        main = []
    }

    private func difficultyChip(_ value: Difficulty?) -> some View {
        Button { level = value } label: {
            HStack(spacing: 6) {
                if let value {
                    Circle().fill(Color(value.color)).frame(width: 11, height: 11)
                        .overlay(Circle().stroke(.white.opacity(0.6)))
                }
                Text(value?.label ?? String(localized: "Tout"))
            }.font(.subheadline.bold()).padding(.horizontal, 12).frame(minHeight: 40)
                .foregroundStyle(level == value ? Alpine.ink : Color.primary)
                .background(level == value ? Alpine.lime : Theme.card, in: .capsule)
        }.buttonStyle(.plain)
    }

    private func courses(_ r: Resort, _ all: [SkiCatalogue.Entry]) -> some View {
        let terms = ResortSearch.normalize(search).split(separator: " ").map(String.init)
        let pool = terms.isEmpty ? main : all.filter(\.named)
        let visible = pool.filter { entry in
            (level == nil || level == entry.difficulty) &&
            terms.allSatisfy { ResortSearch.normalize(entry.name).contains($0) }
        }
        let selected = selectedEntry(r, all)
        let rows = visible.filter { $0.id != selected?.id }
        return List {
            if search.isEmpty {
                Section {
                    Button(action: showStations) { GameBanner(station: r.name, switching: true) }
                        .buttonStyle(.plain).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
            if search.isEmpty && level == nil {
                Section {
                    ForEach(GroomScene.allCases, id: \.self) { scene in
                        Button { job = GroomJob(resort: r, map: pistes.map(for: r), scene: scene) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: scene.symbol).font(.title3).frame(width: 30).foregroundStyle(Theme.accent)
                                VStack(alignment: .leading) {
                                    Text(scene.title).font(.headline)
                                    Text(scene.detail).font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "play.fill").font(.subheadline.bold()).frame(width: 39, height: 39).foregroundStyle(Alpine.ink).background(Alpine.lime, in: .circle)
                            }.frame(minHeight: 52).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                } header: { Text("Conduire la dameuse") }
            }
            Section {
                ScrollView(.horizontal) {
                    HStack(spacing: 7) {
                        difficultyChip(nil)
                        ForEach(Difficulty.allCases.filter { d in pool.contains { $0.difficulty == d } || level == d }, id: \.self) {
                            difficultyChip($0)
                        }
                    }
                }.scrollIndicators(.hidden).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            if let selected {
                Section { row(selected) } header: { Text("Carte") }
            } else if tapped != nil && initial == r && search.isEmpty && level == nil {
                Text("Cette piste ne peut pas être jouée.").font(.subheadline).foregroundStyle(.secondary)
            }
            Section {
                if visible.isEmpty && selected == nil {
                    if terms.isEmpty && level == nil {
                        Text("Pas de piste assez longue et pentue pour une course ici.").foregroundStyle(.secondary)
                    } else {
                        ContentUnavailableView.search(text: search)
                        Button("Effacer la sélection") { search = ""; level = nil }
                    }
                }
                ForEach(rows) { row($0) }
            } header: {
                HStack {
                    Text(terms.isEmpty ? String(localized: "Sélection") : String(localized: "Pistes"))
                    Spacer()
                    Text(verbatim: String(rows.count))
                }.font(.headline).foregroundStyle(Theme.accent).textCase(nil)
            } footer: {
                Text(verbatim: "© IGN · BD TOPO® · RGE ALTI® · Masque forêt 2021–2023 · Licence Ouverte 2.0\nRelief / Terrain : © Mapterhorn · © BEV · © swisstopo · © Kartverket · © Lantmäteriet · © National Land Survey of Finland · © ČÚZK · © ÚGKK SR · © ARSO · GUGiK · geoportal.gov.ro · © Instituto Geográfico Nacional de España · © Bayerische Vermessungsverwaltung · GeoSN, LGL (dl-de/by-2-0) · Autonome Provinz Bozen – Südtirol · Provincia autonoma di Trento · Regione Autonoma Valle d’Aosta · Regione Lombardia · Regione Piemonte (CC BY 4.0)\nForêts / Forests : © ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium (CC BY 4.0)\nBâtiments / Buildings : © OpenStreetMap contributors, Overture Maps Foundation (ODbL) · Microsoft Global ML Building Footprints · Esri Community Maps contributors · Google Open Buildings\n\(Resort.attribution)\nMapzen Terrain Tiles · SRTM / NASA · Produced using Copernicus data and information funded by the European Union - EU-DEM layers.")

            }
        }
        .listSectionSpacing(12).snowBackground()
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher une piste")
        .scrollDismissesKeyboard(.immediately)
    }

    private func selectedEntry(_ r: Resort, _ all: [SkiCatalogue.Entry]) -> SkiCatalogue.Entry? {
        guard let tapped, initial == r, search.isEmpty, level == nil,
              let i = pistes.map(for: r).runs.firstIndex(where: { $0.c == tapped.c }) else { return nil }
        return all.first { $0.sections.contains(i) }
    }

    private func choose(_ target: Resort) {
        search = ""
        level = nil
        entries = nil
        resort = target
        if standalone { selectedID = target.id }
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
                    if entry.powder { Label("Poudreuse", systemImage: "snowflake").font(.caption.bold()).foregroundStyle(.cyan) }
                    if entry.estimated { Text("Relief estimé").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: "play.fill").font(.subheadline.bold()).frame(width: 39, height: 39).foregroundStyle(Alpine.ink).background(Alpine.lime, in: .circle)
            }.frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
