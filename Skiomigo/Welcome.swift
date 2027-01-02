import SwiftUI

struct Welcome: View {
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("weatherOptIn") private var weatherEnabled = false
    @State private var privacy = false
    @State private var entered = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Image("AlpinePoster").resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height).clipped()
                    .scaleEffect(entered || reduce ? 1 : 1.07)
                    .accessibilityHidden(true)
                LinearGradient(colors: [.clear, Alpine.ink.opacity(0.94), Alpine.ink],
                               startPoint: .top, endPoint: .bottom)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Spacer(minLength: 54)
                        Wordmark().font(.largeTitle).foregroundStyle(Alpine.lime)
                        Text("Le ski appartient à tout le monde.").font(.largeTitle.bold())
                        Label("Explorez les stations et les remontées, puis rejouez les pistes en 3D.", systemImage: "gamecontroller.fill")
                        Label("Démarrez sur un seul appareil, iPhone ou Apple Watch. Attendez le signal GPS.", systemImage: "location.fill")
                        Label("Retrouvez vos descentes et votre vidéo dans le Journal.", systemImage: "film")
                        Text("Skiomigo est gratuite pour les particuliers, sans abonnement. Le tracker GPS restera sans publicité.")
                            .foregroundStyle(Alpine.lime).font(.headline)
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle("Météo", isOn: $weatherEnabled)
                            Text("Si activée, la météo envoie les dates, la position et l’altitude arrondies à Open-Meteo. Ses journaux peuvent garder l’adresse IP et les coordonnées pendant 90 jours.").font(.footnote).fixedSize(horizontal: false, vertical: true)
                            Button { privacy = true } label: { Text("Confidentialité").underline().foregroundStyle(Alpine.lime) }
                        }
                        Button(action: finish) {
                            Text("Découvrir Skiomigo").bold().frame(maxWidth: .infinity, minHeight: 58)
                                .background(Alpine.lime, in: Capsule()).foregroundStyle(Alpine.ink)
                        }
                    }
                    .frame(maxWidth: 490, minHeight: max(0, geo.size.height - 70), alignment: .bottomLeading)
                    .padding(28).frame(maxWidth: .infinity)
                }
            }.foregroundStyle(Alpine.ivory)
        }
        .background(Alpine.ink.ignoresSafeArea())
        .sheet(isPresented: $privacy) {
            NavigationStack {
                PrivacyPage().toolbar { Button("OK") { privacy = false } }
            }
        }
        .onAppear { withAnimation(reduce ? nil : .easeOut(duration: 1.4)) { entered = true } }
    }
}

struct Souvenir: View {
    let session: SkiSession
    let station: String?
    @State private var image: Image?

    private var poster: some View {
        VStack(alignment: .leading, spacing: 10) {
            Wordmark().font(.title2).foregroundStyle(Alpine.lime)
            Spacer()
            Text(station ?? String(localized: "Ma journée de ski"))
                .font(.system(size: 42, weight: .black)).italic().lineLimit(2).minimumScaleFactor(0.6)
            Text(session.startDate.formatted(.dateTime.day().month(.wide).year())).font(.headline)
            ElevationLine(values: SessionSummary(session).profile).frame(height: 62)
            HStack {
                metric("Distance à ski", Format.kilometers(session.stats.skiDistance) + " km")
                metric("Dénivelé", Format.meters(session.stats.verticalDrop) + " m")
                metric("Descentes", String(session.stats.runCount))
            }
        }
        .padding(22).foregroundStyle(Alpine.ivory).frame(width: 360, height: 450)
        .background {
            Image("AlpinePoster").resizable().scaledToFill()
                .frame(width: 360, height: 450).clipped()
                .overlay(LinearGradient(colors: [Alpine.ink.opacity(0.7), .clear, Alpine.ink, Alpine.ink],
                                        startPoint: .top, endPoint: .bottom))
        }.environment(\.dynamicTypeSize, .medium)
    }

    private func metric(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption)
            Text(value).font(.title3.bold())
        }.lineLimit(1).minimumScaleFactor(0.55).frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        if let image {
            ShareLink(item: image, preview: SharePreview("Skiomigo", image: image)) {
                Label("Partager la carte souvenir", systemImage: "photo")
            }.buttonStyle(.bordered)
        } else {
            Button("Créer une carte souvenir") {
                let renderer = ImageRenderer(content: poster)
                renderer.scale = 3
                if let output = renderer.uiImage { image = Image(uiImage: output) }
            }.buttonStyle(.bordered)
        }
    }
}
