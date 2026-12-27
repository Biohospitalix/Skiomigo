import SwiftUI

struct Webcam: Codable, Identifiable, Hashable {
    let n: String
    let u: String
    var id: String { u }

    var url: URL? {
        guard let url = URL(string: u), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        return url
    }
}

enum Webcams {
    // Seul le catalogue livré avec l'app fournit les destinations. Les anciennes
    // préférences locales ne peuvent sélectionner qu'une entrée de cette station.
    private static let catalog: [String: [Webcam]] = {
        guard let url = Bundle.main.url(forResource: "webcams", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [Webcam]].self, from: data)) ?? [:]
    }()

    static func listed(for resort: Resort) -> [Webcam] {
        (catalog[resort.id] ?? []).filter { $0.url != nil }
    }

    static func favorites(for resort: Resort) -> Set<String> {
        let defaults = UserDefaults.standard
        if let saved = defaults.stringArray(forKey: "favoriteCameras-\(resort.id)") {
            return Set(saved)
        }
        guard let data = defaults.data(forKey: "webcams-\(resort.id)"),
              let legacy = try? JSONDecoder().decode([Webcam].self, from: data) else { return [] }
        return Set(legacy.map(\.id)).intersection(listed(for: resort).map(\.id))
    }
}

struct WebcamsView: View {
    @Environment(\.dismiss) private var dismiss
    let resort: Resort
    @State private var favorites = Set<String>()

    var body: some View {
        let cameras = Webcams.listed(for: resort)
        let pinned = cameras.filter { favorites.contains($0.id) }
        let other = cameras.filter { !favorites.contains($0.id) }
        NavigationStack {
            List {
                if !pinned.isEmpty {
                    Section("Mes webcams") { ForEach(pinned) { row($0) } }
                }
                Section {
                    ForEach(other) { row($0) }
                    if cameras.isEmpty {
                        Text("Aucune webcam répertoriée pour cette station.")
                    }
                } header: {
                    if !other.isEmpty { Text("Répertoriées") }
                } footer: {
                    Text("Liens © contributeurs OpenStreetMap (ODbL). Réseau requis ; certains peuvent ne plus fonctionner.")
                }
            }
            .navigationTitle("Webcams · \(resort.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fermer") { dismiss() } }
            .onAppear { favorites = Webcams.favorites(for: resort) }
        }
    }

    @ViewBuilder private func row(_ camera: Webcam) -> some View {
        if let url = camera.url {
            let pinned = favorites.contains(camera.id)
            HStack {
                Link(destination: url) {
                    Label { Text(verbatim: camera.n) } icon: { Image(systemName: "arrow.up.right.square") }
                }
                Spacer()
                Button {
                    if pinned { favorites.remove(camera.id) } else { favorites.insert(camera.id) }
                    UserDefaults.standard.set(favorites.sorted(), forKey: "favoriteCameras-\(resort.id)")
                } label: {
                    Label(pinned ? String(localized: "Retirer") : String(localized: "Ajouter une webcam"),
                          systemImage: pinned ? "star.fill" : "star")
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
            }
        }
    }
}
