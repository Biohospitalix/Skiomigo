import StoreKit
import SwiftUI

/// Un pourboire est un consommable sans droit à débloquer.
@MainActor @Observable
final class Coffee {
    static let id = (Bundle.main.bundleIdentifier ?? "org.example.skiomigo") + ".coffee"
    private(set) var product: Product?
    private(set) var buying = false
    var notice: String?

    func observe() async {
        async let recovery: Void = resumePurchases()
        for await update in StoreKit.Transaction.updates {
            await finish(update)
        }
        await recovery
    }

    private func resumePurchases() async {
        for await value in StoreKit.Transaction.unfinished { await finish(value) }
    }

    private func finish(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result else {
            notice = String(localized: "Achat non vérifié")
            return
        }
        guard transaction.productID == Self.id, transaction.productType == .consumable else { return }
        if transaction.revocationDate == nil { notice = String(localized: "Merci pour le café !") }
        await transaction.finish()
    }

    func load() async {
        guard product == nil, AppStore.canMakePayments else { return }
        product = try? await Product.products(for: [Self.id]).first { $0.id == Self.id && $0.type == .consumable }
    }

    func buy() async {
        guard let product, !buying, AppStore.canMakePayments else { return }
        buying = true
        notice = nil
        defer { buying = false }
        do {
            switch try await product.purchase() {
            case .success(let result): await finish(result)
            case .pending: notice = String(localized: "En attente de validation")
            case .userCancelled: break
            @unknown default: notice = String(localized: "Achat non vérifié")
            }
        } catch { notice = error.localizedDescription }
    }
}

struct SupportSection: View {
    @Environment(Coffee.self) private var coffee

    var body: some View {
        Section {
            Link(destination: URL(string: "mailto:contact@kilomigo.com?subject=Skiomigo")!) {
                Label("Donner mon avis", systemImage: "bubble.left.and.bubble.right")
            }
            Text(verbatim: "contact@kilomigo.com").textSelection(.enabled).font(.footnote)
            NavigationLink("Confidentialité") { PrivacyPage() }
            if let product = coffee.product {
                Button { Task { await coffee.buy() } } label: {
                    HStack {
                        Label("M’offrir un café", systemImage: "cup.and.saucer.fill")
                        Spacer()
                        if coffee.buying { ProgressView() } else { Text(product.displayPrice) }
                    }
                }.disabled(coffee.buying)
                Text("Pourboire unique et facultatif. Toutes les fonctions sont déjà incluses.").font(.footnote)
            }
            if let notice = coffee.notice { Text(notice).font(.callout.bold()) }
        } header: {
            Wordmark().font(.title2).textCase(nil)
        } footer: {
            Text("Skiomigo est gratuite, sans abonnement et sans pub. Et ça le restera.")
        }
        .task { await coffee.load() }
    }
}

struct PrivacyPage: View {
    var body: some View {
        List {
            Section("Skiomigo") {
                Text("Aucun compte, aucune publicité, aucun suivi publicitaire. Les sorties GPS et les statistiques sont enregistrées sur l’appareil et transférées de la montre à l’iPhone jumelé.")
                Text("Supprimez une sortie dans le Journal. La copie de la montre reste jusqu’à la suppression de ses données. Gérez les autorisations dans Réglages et les entraînements dans Santé.")
            }
            Section("Apple Santé") {
                Text("Avec votre autorisation, l’iPhone lit et mémorise le poids pour estimer les calories. La montre lit le pouls et les calories. Santé peut recevoir les entraînements et le parcours de l’iPhone.")
            }
            Section("Météo") {
                Text("La météo utilise les dates, une altitude arrondie et une position à deux décimales. Open-Meteo peut conserver des journaux techniques avec adresse IP et coordonnées pendant 90 jours. Désactivez la météo dans les réglages de Skiomigo.")
                Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/en/terms")!)
            }
            Section("Pistes") {
                Text("La dernière vidéo reste dans le Journal jusqu’à son retrait ou son remplacement. La copie ajoutée à Photos peut être synchronisée avec iCloud. Supprimez-la séparément dans Photos.")
                Text("Plans, les webcams et Photos iCloud peuvent utiliser le réseau. Les médias sont associés par heure. Vérifiez le tracé, les photos et le son avant de partager un export.")
                Link("© OpenStreetMap · ODbL", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                Link("OpenSkiData", destination: URL(string: "https://openskidata.org")!)
            }
            Section {
                Text("Apple traite les pourboires. Si vous envoyez un avis, votre adresse et votre message servent à vous répondre. Vous pouvez demander leur suppression par courriel.")
                Link("contact@kilomigo.com", destination: URL(string: "mailto:contact@kilomigo.com")!)
            }
            Section("Mentions légales") {
                Text("Projet personnel édité sous le pseudonyme Biohospitalix. Hébergement du site sur GitHub Pages.")
                Text("GitHub enregistre les adresses IP des visiteurs du site pour la sécurité. Les contributions au dépôt sont publiques. Apple traite les diagnostics et retours TestFlight.")
                Text("Les pistes et mesures sont indicatives. Suivez le balisage local. Demandez l’accord des personnes identifiables avant de partager vos souvenirs.")
                Text("Le Top 10 du jeu contacte kilomigo.com à son ouverture. Rien n’est publié sans toucher Publier : pseudo, score, discipline et piste. Pour retirer un score, écrivez-nous.")
                Text("Pour accéder à vos données, les rectifier, demander leur effacement ou vous opposer à leur utilisation, écrivez à contact@kilomigo.com. Vous pouvez saisir la CNIL.")
                Link("Mentions légales", destination: URL(string: "https://biohospitalix.github.io/Skiomigo/\(Bundle.main.preferredLocalizations.first ?? "fr").html#legal")!)
            }
        }.navigationTitle("Confidentialité").navigationBarTitleDisplayMode(.inline)
    }
}
