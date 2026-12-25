import SafariServices
import SwiftUI

struct Webcam: Codable, Identifiable, Hashable {
    let n: String
    let u: String
    var id: String { u }
    var url: URL? { URL(string: u) }
}

/// Webcams connues d'OpenStreetMap, plus celles ajoutées à la main.
enum Webcams {
    private static let listed: [String: [Webcam]] = {
        guard let url = Bundle.main.url(forResource: "webcams", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [Webcam]].self, from: data)) ?? [:]
    }()

    static func listed(for resort: Resort) -> [Webcam] { listed[resort.id] ?? [] }

    static func custom(for resort: Resort) -> [Webcam] {
        guard let data = UserDefaults.standard.data(forKey: "webcams-\(resort.id)") else { return [] }
        return (try? JSONDecoder().decode([Webcam].self, from: data)) ?? []
    }

    static func save(_ cameras: [Webcam], for resort: Resort) {
        UserDefaults.standard.set(try? JSONEncoder().encode(cameras), forKey: "webcams-\(resort.id)")
    }
}

struct WebcamsView: View {
    @Environment(\.dismiss) private var dismiss
    let resort: Resort
    @State private var custom: [Webcam] = []
    @State private var shown: Webcam?
    @State private var adding = false
    @State private var name = ""
    @State private var address = ""

    private var search: Webcam {
        var url = URLComponents(string: "https://duckduckgo.com/")!
        url.queryItems = [URLQueryItem(name: "q", value: "webcam \(resort.name) ski")]
        return Webcam(n: String(localized: "Chercher sur le web"), u: url.url!.absoluteString)
    }

    var body: some View {
        NavigationStack {
            List {
                if !custom.isEmpty {
                    Section("Mes webcams") {
                        ForEach(custom) { row($0) }
                            .onDelete {
                                custom.remove(atOffsets: $0)
                                Webcams.save(custom, for: resort)
                            }
                    }
                }
                Section {
                    ForEach(Webcams.listed(for: resort)) { row($0) }
                    if Webcams.listed(for: resort).isEmpty {
                        Text("Aucune webcam répertoriée pour cette station.").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Répertoriées")
                } footer: {
                    Text("Liens © contributeurs OpenStreetMap (ODbL). Réseau requis ; certains peuvent ne plus fonctionner.")
                }
                Section {
                    row(search)
                    Button("Ajouter une webcam", systemImage: "plus") { adding = true }
                }
            }
            .navigationTitle("Webcams · \(resort.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fermer") { dismiss() } }
            .sheet(item: $shown) { camera in
                if let url = camera.url { SafariView(url: url).ignoresSafeArea() }
            }
            .alert("Ajouter une webcam", isPresented: $adding) {
                TextField("Nom", text: $name)
                TextField("Adresse de la page", text: $address)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Ajouter") {
                    var text = address.trimmingCharacters(in: .whitespaces)
                    if !text.isEmpty, !text.lowercased().hasPrefix("http") { text = "https://" + text }
                    if let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil {
                        custom.append(Webcam(n: name.isEmpty ? url.host()! : name, u: text))
                        Webcams.save(custom, for: resort)
                    }
                    (name, address) = ("", "")
                }
                Button("Annuler", role: .cancel) { (name, address) = ("", "") }
            }
            .onAppear { custom = Webcams.custom(for: resort) }
        }
    }

    private func row(_ camera: Webcam) -> some View {
        Button {
            shown = camera
        } label: {
            // Seul nom générique écrit par Tools/build_webcams.py.
            Label(camera.n == "Site officiel de la station" ? String(localized: "Site officiel de la station") : camera.n,
                  systemImage: "web.camera")
        }
    }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
