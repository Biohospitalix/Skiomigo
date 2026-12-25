import SwiftUI

struct CommunityView: View {
    private let repo = URL(string: "https://github.com/Biohospitalix/Skiomigo/")!

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        Wordmark().foregroundStyle(Alpine.lime).font(.headline)
                        Text("Le ski appartient à tout le monde.")
                            .font(.system(.title, design: .rounded, weight: .black))
                            .foregroundStyle(Alpine.ivory)
                        Link(destination: repo.appending(path: "discussions/categories/ideas")) {
                            Label("Proposer une idée ou voter", systemImage: "lightbulb.fill")
                                .font(.subheadline.bold()).padding(12)
                                .background(Alpine.lime, in: Capsule()).foregroundStyle(Alpine.ink)
                        }.buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Alpine.pine.overlay { Relief() })
                }
                Section {
                    action("Signaler un bug", "ladybug", "issues/new?template=bug.yml")
                    action("Corriger une piste ou une webcam", "mountain.2", "issues/new?template=resort.yml")
                    action("Améliorer une traduction", "globe", "issues/new?template=translation.yml")
                    action("Consulter la feuille de route", "map", "blob/main/ROADMAP.md")
                    action("Contribuer au code", "chevron.left.forwardslash.chevron.right", "blob/main/CONTRIBUTING.md")
                    action("Voir les contributeurs", "person.2", "graphs/contributors")
                } header: {
                    Text("Participer sur GitHub")
                } footer: {
                    Text("Les échanges sont publics. Ne partagez ni données personnelles, ni traces GPS, ni données de santé.")
                }
                Link(destination: URL(string: "https://biohospitalix.github.io/Skiomigo/#beta")!) {
                    Label("Rejoindre la bêta TestFlight", systemImage: "airplane")
                }
                SupportSection()
            }
            .navigationTitle("Communauté")
        }
    }

    private func action(_ title: LocalizedStringKey, _ symbol: String, _ path: String) -> some View {
        Link(destination: URL(string: path, relativeTo: repo)!.absoluteURL) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
