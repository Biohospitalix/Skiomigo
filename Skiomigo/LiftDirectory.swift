import MapKit
import SwiftUI

struct LiftSelection: Identifiable {
    let id = UUID()
    let resort: Resort
    let index: Int?
}

private extension Piste {
    var liftTypeName: String {
        switch t {
        case "chair_lift": String(localized: "Télésiège")
        case "platter": String(localized: "Téléski à assiette")
        case "t-bar": String(localized: "Arbalète")
        case "j-bar", "drag_lift": String(localized: "Téléski")
        case "rope_tow": String(localized: "Fil neige")
        case "magic_carpet": String(localized: "Tapis roulant")
        case "gondola": String(localized: "Télécabine")
        case "cable_car": String(localized: "Téléphérique")
        case "mixed_lift": String(localized: "Télémix")
        case "funicular": String(localized: "Funiculaire")
        case "railway": String(localized: "Train")
        default: String(localized: "Remontée mécanique")
        }
    }

    var liftTitle: String { n.isEmpty ? liftTypeName : n }
}

struct LiftDirectory: View {
    let selection: LiftSelection
    let lifts: [Piste]
    @Environment(\.dismiss) private var dismiss
    @State private var byYear = false
    @State private var reportsOnly = false
    @State private var query = ""
    @State private var catalogue: [String: LiftFacts] = [:]
    @State private var unavailable = false
    @State private var path: [Int]

    init(selection: LiftSelection, lifts: [Piste]) {
        self.selection = selection
        self.lifts = lifts
        _path = State(initialValue: selection.index.map { [$0] } ?? [])
    }

    private var results: [Int] {
        lifts.indices.filter { index in
            let lift = lifts[index]
            let facts = catalogue[lift.liftKey]
            if reportsOnly && facts?.report == nil { return false }
            return query.isEmpty || [lift.n, lift.liftTypeName, facts?.maker ?? "", facts?.installed ?? "",
                                     facts?.cairn?.station ?? ""]
                .contains { $0.localizedStandardContains(query) }
        }.sorted {
            if byYear {
                let left = catalogue[lifts[$0].liftKey]?.installed ?? "9999"
                let right = catalogue[lifts[$1].liftKey]?.installed ?? "9999"
                if left != right { return left < right }
            }
            return lifts[$0].liftTitle.localizedStandardCompare(lifts[$1].liftTitle) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section(selection.resort.name) {
                    ForEach(results, id: \.self) { index in
                        let lift = lifts[index]
                        let facts = catalogue[lift.liftKey]
                        NavigationLink(value: index) {
                            VStack(alignment: .leading) {
                                Text(lift.liftTitle).font(.headline)
                                HStack {
                                    if !lift.n.isEmpty { Text(lift.liftTypeName) }
                                    if let length = facts?.cairn?.length { Text("\(length) m") }
                                    else { Text("≈ \(lift.mapLength) m") }
                                    if facts?.report != nil || facts?.source != nil {
                                        Image(systemName: "book.fill").foregroundStyle(.blue)
                                            .accessibilityLabel("Documentation")
                                    }
                                }.font(.subheadline).foregroundStyle(.secondary)
                                let history = [facts?.maker, facts?.installed].compactMap { $0 }
                                if !history.isEmpty {
                                    Text(history.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Nom, type, constructeur ou année")
            .overlay { if results.isEmpty { ContentUnavailableView.search(text: query) } }
            .navigationTitle("Remontées")
            .navigationDestination(for: Int.self) { index in
                let lift = lifts[index]
                LiftDetail(lift: lift, resort: selection.resort, facts: catalogue[lift.liftKey], unavailable: unavailable)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if lifts.contains(where: { catalogue[$0.liftKey]?.cairn != nil }) {
                        Menu("Trier et filtrer", systemImage: "line.3.horizontal.decrease.circle") {
                            Toggle("Les plus anciennes en premier", isOn: $byYear)
                            Toggle("Avec reportage RM.net", isOn: $reportsOnly)
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } }
            }
        }
        .task {
            do { catalogue = try await LiftFacts.load() }
            catch { unavailable = true }
        }
    }
}

private struct LiftDetail: View {
    let lift: Piste
    let resort: Resort
    let facts: LiftFacts?
    let unavailable: Bool

    var body: some View {
        List {
            Section {
                Map(interactionModes: []) {
                    MapPolyline(coordinates: lift.coordinates).stroke(.purple, lineWidth: 4)
                }
                .mapStyle(.standard(elevation: .realistic))
                .frame(height: 180).listRowInsets(EdgeInsets())
                Text(facts?.cairn?.category ?? lift.liftTypeName).font(.headline)
                route
            }
            history
            if let facts {
                equipment(facts)
                if let data = facts.cairn { operation(data) }
            } else if unavailable {
                Text("Données techniques indisponibles.")
            }
            sources
        }
        .navigationTitle(lift.liftTitle).navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var route: some View {
        let data = facts?.cairn
        if let low = data?.bottom, let high = data?.top {
            LabeledContent("Gare aval") { Text("\(low) m") }
            LabeledContent("Gare amont") { Text("\(high) m") }
            LabeledContent("Dénivelé") { Text("\(high - low) m") }
        } else if let ends = facts?.ends, ends.count == 2 {
            LabeledContent("Altitude basse estimée") { Text("≈ \(ends[0]) m") }
            LabeledContent("Altitude haute estimée") { Text("≈ \(ends[1]) m") }
            LabeledContent("Dénivelé") {
                if let rise = facts?.rise { Text("\(rise) m") }
                else { Text("≈ \(ends[1] - ends[0]) m") }
            }
        }
        if let length = data?.length ?? facts?.length {
            LabeledContent("Longueur de ligne") { Text("\(length) m") }
        } else {
            LabeledContent("Distance sur la carte") { Text("≈ \(lift.mapLength) m") }
        }
        if let seconds = facts?.duration {
            LabeledContent("Temps de trajet") {
                Text(Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds])))
            }
        }
    }

    private func reportURL(_ slug: String) -> URL? {
        URL(string: "https://www.remontees-mecaniques.net/bdd/reportage-\(slug).html")
    }

    private var searchURL: URL? {
        var url = URLComponents(string: "https://www.google.com/search")
        let place = facts?.cairn?.station ?? resort.name
        let search = "site:remontees-mecaniques.net/bdd/reportage- \(place) \(lift.n)"
        url?.queryItems = [URLQueryItem(name: "q", value: search)]
        return url?.url
    }

    private var history: some View {
        Section("Histoire et reportages") {
            if let maker = facts?.maker { LabeledContent("Constructeur", value: maker) }
            if let year = facts?.installed { LabeledContent("Année de pose", value: year) }
            if let year = facts?.start, year != facts?.installed {
                LabeledContent("Mise en service", value: year)
            }
            if let report = facts?.report, let url = reportURL(report) {
                Link("Reportage sur Remontées-Mécaniques.net", destination: url)
            }
            if let other = facts?.related, let url = reportURL(other) {
                Link("Autre appareil du même nom sur RM.net", destination: url)
            }
            if let slug = facts?.stationLink,
               let url = URL(string: "https://www.remontees-mecaniques.net/bdd/station-\(slug).html") {
                Link("Reportages de la station sur RM.net", destination: url)
            } else if resort.country == nil || resort.country == "FR", facts?.report == nil, let url = searchURL {
                Link("Rechercher sur RM.net via Google", destination: url)
            }
            if let source = facts?.source, let url = URL(string: source) {
                Link("Fiche du constructeur", destination: url)
            }
        }
    }

    private func equipment(_ f: LiftFacts) -> some View {
        Section {
            if let name = f.operator { LabeledContent("Exploitant", value: name) }
            if let places = f.occupancy { LabeledContent("Places par véhicule", value: String(places)) }
            if let vehicles = f.vehicles { LabeledContent("Véhicules", value: String(vehicles)) }
            if f.cairn?.up == nil, let flow = f.flow ?? f.capacity?.formatted() {
                LabeledContent("Débit") { Text("\(flow) pers./h") }
            }
            if let detachable = f.detachable {
                LabeledContent("Attache") { if detachable { Text("Débrayable") } else { Text("Fixe") } }
            }
            if f.bubble == true { Label("Bulle de protection", systemImage: "wind") }
            if f.heating == true { Label("Chauffage", systemImage: "thermometer.medium") }
            if let motor = f.cairn?.motor { LabeledContent("Gare motrice", value: motor.capitalized) }
            if f.cairn?.difficult == true { Text("Téléski classé difficile") }
        }
    }

    private func operation(_ data: LiftFacts.Cairn) -> some View {
        Section {
            LabeledContent("Station", value: data.station)

            if let speed = data.speed {
                LabeledContent("Vitesse en montée") { Text("\(speed.formatted()) m/s") }
            }
            if let speed = data.downSpeed {
                LabeledContent("Vitesse en descente") { Text("\(speed.formatted()) m/s") }
            }
            if let up = data.up {
                LabeledContent("Débit en montée") { Text("\(up.formatted()) pers./h") }
            }
            if let down = data.down {
                LabeledContent("Débit en descente") { Text("\(down.formatted()) pers./h") }
            }
            if let season = data.season { LabeledContent("Saison", value: season) }
            if data.night == true { Text("Exploitation nocturne déclarée") }
        } header: {
            Text("Exploitation")
        } footer: {
            Text("Vitesses et débits autorisés au 1ᵉʳ août 2026. Les conditions du jour peuvent varier.")
        }
    }

    private var sources: some View {
        Section("Sources") {
            if let id = facts?.refFRCAIRN, facts?.cairn != nil,
               let url = URL(string: "https://www.strmtg.developpement-durable.gouv.fr/base-de-donnees-cairn-a398.html") {
                Link("STRMTG · CAIRN n° \(id)", destination: url)
                Text("Registre du 1ᵉʳ août 2026 · Licence Ouverte 2.0").font(.caption)
            }
            if let way = facts?.way, let url = URL(string: "https://www.openstreetmap.org/way/\(way)") {
                Link("Tracé OpenStreetMap", destination: url)
            }
            Text(Resort.attribution).font(.caption).foregroundStyle(.secondary)
        }
    }
}
