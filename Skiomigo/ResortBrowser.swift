import SwiftUI
import CoreLocation

// Les mêmes noms, alias et règles de recherche dans Plans et Jouer.
struct ResortSearch {
    static func normalize(_ raw: String) -> String {
        raw.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.map {
                switch $0 {
                case "st": "saint"
                case "ste": "sainte"
                case "trois": "3"
                default: $0
                }
            }.joined(separator: " ")
    }

    struct Item: Identifiable {
        let resort: Resort
        let name, text: String
        var id: String { resort.id }
    }
    let items: [Item]
    let countries: [String]
    let totals: [String: Int]
    static func countryName(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    init(_ resorts: [Resort]) {
        var aliases = Dictionary(uniqueKeysWithValues: SkiCatalogue.featured)
        aliases["775634f8f5f5b072"] = "Les Sybelles Saint Sorlin d'Arves Le Corbier La Toussuire"
        aliases["68b126bc3175516c"] = "Les Trois Vallées Méribel Courchevel Val Thorens Les Menuires"
        let counts = Dictionary(grouping: resorts, by: { $0.country ?? "FR" }).mapValues(\.count)
        totals = counts
        countries = counts.keys.sorted { Self.countryName($0).localizedStandardCompare(Self.countryName($1)) == .orderedAscending }
        items = resorts.map { r in
            let code = r.country ?? "FR"
            let english = Locale(identifier: "en").localizedString(forRegionCode: code) ?? ""
            return Item(resort: r, name: Self.normalize(r.name),
                        text: Self.normalize([r.name, r.region, r.countryName, english, code, aliases[r.id] ?? ""].joined(separator: " ")))
        }
    }

    func results(query: String, country: String, favorite: String, position: CLLocation?) -> [Item] {
        let key = Self.normalize(query)
        let words = key.split(separator: " ").map(String.init)
        let filtered = items.filter { item in
            (country.isEmpty || (item.resort.country ?? "FR") == country) &&
            words.allSatisfy { item.text.contains($0) }
        }
        let featured = SkiCatalogue.featured.map { $0.0 }
        return filtered.map { item -> (Item, Int, Double) in
            let rank: Int
            if !key.isEmpty {
                rank = item.name == key ? 0 : item.name.hasPrefix(key) ? 1 :
                    words.allSatisfy { item.name.contains($0) } ? 2 : 3
            } else if item.id == favorite { rank = -1 }
            else if position == nil, let i = featured.firstIndex(of: item.id) { rank = i }
            else { rank = featured.count }
            let order = position.map { item.resort.distance(to: $0.coordinate) } ?? -Double(item.resort.runCount)
            return (item, rank, order)
        }.sorted { ($0.1, $0.2, $0.0.name) < ($1.1, $1.2, $1.0.name) }.map { $0.0 }
    }
}

struct ResortBrowser<Header: View>: View {
    @Environment(PisteStore.self) private var pistes
    @State private var directory: ResortSearch?
    @Binding var query: String
    @Binding var country: String
    @Binding var favorite: String
    var position: CLLocation?
    var openLifts: ((Resort) -> Void)?
    let select: (Resort) -> Void
    @ViewBuilder let header: () -> Header

    private func countryStrip(_ index: ResortSearch) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Pays", selection: $country) {
                        Text("Tous les pays").tag("")
                        ForEach(index.countries, id: \.self) { code in
                            Text(verbatim: "\(ResortSearch.countryName(code))  ·  \(index.totals[code] ?? 0)").tag(code)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "globe.europe.africa.fill")
                        Text(country.isEmpty ? String(localized: "Pays") : ResortSearch.countryName(country))
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }.padding(.horizontal, 14).frame(minHeight: 40)
                        .background(Alpine.ink, in: .capsule).foregroundStyle(Alpine.lime)
                }
                if !country.isEmpty {
                    Button { country = "" } label: { Label("Tout", systemImage: "xmark.circle.fill") }
                        .padding(.horizontal, 10).frame(minHeight: 40).background(Theme.card, in: .capsule)
                }
                ForEach(["FR","CH","IT","AT","DE","ES","NO"].filter { $0 != country && index.totals[$0] != nil }, id: \.self) { code in
                    Button { country = code } label: {
                        Text(verbatim: ResortSearch.countryName(code)).padding(.horizontal, 14)
                            .frame(minHeight: 40).background(Theme.card, in: .capsule)
                    }
                }
            }.font(.subheadline.bold()).buttonStyle(.plain)
        }.scrollIndicators(.hidden)
    }

    private func row(_ r: Resort) -> some View {
        HStack(spacing: 8) {
            Button { select(r) } label: {
                HStack(spacing: 12) {
                    Image(systemName: r.id == favorite ? "star.fill" : openLifts == nil ? "mountain.2.fill" : "map.fill")
                        .foregroundStyle(Theme.accent).frame(width: 38, height: 42)
                        .background(Theme.accent.opacity(0.08), in: .rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.name).font(.headline).foregroundStyle(.primary).multilineTextAlignment(.leading)
                        Text(verbatim: r.locationLabel).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if openLifts == nil || r.liftCount == 0 {
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
            }
            if let openLifts, r.liftCount > 0 {
                Button { openLifts(r) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "cablecar").font(.headline)
                        Text(verbatim: String(r.liftCount)).font(.caption2.bold().monospacedDigit())
                    }.frame(width: 46, height: 48).foregroundStyle(Theme.accent)
                        .background(Theme.accent.opacity(0.08), in: .rect(cornerRadius: 12))
                }.accessibilityLabel("Remontées mécaniques").accessibilityValue(Text(verbatim: String(r.liftCount)))
            }
        }.buttonStyle(.plain)
        .swipeActions {
            Button(r.id == favorite ? String(localized: "Retirer") : String(localized: "Par défaut"), systemImage: "star") {
                favorite = r.id == favorite ? "" : r.id
            }.tint(.yellow)
        }
    }

    var body: some View {
        List {
            if let directory {
                let hits = directory.results(query: query, country: country, favorite: favorite, position: position)
                if query.isEmpty && country.isEmpty { Section { header() } }
                Section {
                    countryStrip(directory)
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                }
                Section {
                    if hits.isEmpty {
                        ContentUnavailableView.search(text: query)
                        Button("Effacer la sélection") { query = ""; country = "" }
                    }
                    ForEach(hits) { item in row(item.resort) }
                } header: {
                    HStack {
                        Text("Stations").font(.headline)
                        Spacer()
                        Text(verbatim: String(hits.count)).monospacedDigit()
                    }.textCase(nil).foregroundStyle(Theme.accent)
                } footer: { Text(verbatim: Resort.attribution) }
            } else { ProgressView() }
        }
        .listSectionSpacing(12)
        .scrollDismissesKeyboard(.immediately)
        .snowBackground()
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Station, région ou pays")
        .task {
            guard directory == nil else { return }
            let resorts = pistes.resorts
            directory = await Task.detached(priority: .userInitiated) { ResortSearch(resorts) }.value
        }
    }
}

// Capture de la scène de départ d’Edelweiss. Le cadrage laisse le texte à gauche.
struct GameBanner: View {
    let station: String
    var switching = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 9) {
                Text(station).font(.headline.weight(.black)).italic()
                    .foregroundStyle(Alpine.ivory).lineLimit(2).minimumScaleFactor(0.75)
                Label(switching ? String(localized: "Changer de station") : String(localized: "Jouer en 3D"),
                      systemImage: switching ? "arrow.left.arrow.right" : "gamecontroller.fill")
                    .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.horizontal, 14).frame(minHeight: 40)
                    .foregroundStyle(Alpine.ink).background(Alpine.lime, in: .capsule)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: 92, height: 1)
        }.padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 104)
            .background {
                GeometryReader { geo in
                    let h = geo.size.height
                    let w = min(h * 1.21, geo.size.width * 0.51)
                    ZStack(alignment: .topTrailing) {
                        Alpine.ink
                        Image("GamePoster").resizable()
                            .frame(width: h * 1.22, height: h * 2.65)
                            .offset(y: -h * 0.49)
                            .frame(width: w, height: h, alignment: .top)
                            .clipped()
                            .mask(LinearGradient(colors: [.clear, .white, .white],
                                startPoint: .leading, endPoint: .trailing))
                    }.frame(width: geo.size.width, height: h)
                }.accessibilityHidden(true)
            }.clipShape(.rect(cornerRadius: 20)).contentShape(Rectangle())
    }
}
