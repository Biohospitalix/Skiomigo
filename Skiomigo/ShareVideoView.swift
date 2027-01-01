import AVKit
import PhotosUI
import SwiftUI

/// Résumé de la journée ou vidéo enrichie : choix des médias, annotations, puis partage.
struct ShareVideoView: View {
    @Environment(\.dismiss) private var dismiss
    let track: DayTrack
    let resort: Resort?
    let photos: [DayPhoto]

    @State private var kind = StoryVideo.Kind.summary
    @State private var automatic = true
    @State private var manualCover: String?
    @State private var discovered: [DayPhoto] = []
    @State private var chosen: Set<String> = []
    /// Ajoutés depuis la galerie, en plus de ceux des heures de ski.
    @State private var extra: [DayPhoto] = []
    @State private var picked: [PhotosPickerItem] = []
    @State private var single: String?
    @State private var annotations = StoryAnnotations()
    @State private var annotating = false
    private let export = VideoExport.shared
    @State private var showingExport = false
    @State private var error: String?
    /// Descentes rejouées en 3D dans le résumé. Nil : choix automatique.
    @AppStorage("storyRelive") private var reliving = true
    @State private var picks: Set<Int>?
    @AppStorage("game.avatar") private var avatar = SkiStyle.alpine
    @AppStorage("game.sky") private var sky = SkiSky.clear
    @Environment(PisteStore.self) private var pistes

    private var runs: [Segment] { track.segments.filter { $0.kind == .run } }
    /// La plus rapide, puis celle au plus grand dénivelé.
    private var suggested: Set<Int> {
        let fastest = runs.max { $0.maxSpeed < $1.maxSpeed }
        let longest = runs.filter { $0.id != fastest?.id }.max { $0.vertical < $1.vertical }
        return Set([fastest, longest].compactMap { $0?.id })
    }
    private var relived: [Segment] {
        guard reliving, kind == .summary else { return [] }
        let chosen = picks ?? suggested
        return runs.filter { chosen.contains($0.id) }
    }

    private var library: [DayPhoto] { discovered.isEmpty ? photos : discovered }
    private var all: [DayPhoto] { library + extra }
    private func score(_ item: DayPhoto) -> Int {
        (item.selfie && !item.isVideo ? 8 : 0) + (item.asset.isFavorite ? 4 : 0) + (item.isVideo ? 0 : 1)
            + (item.asset.pixelHeight > item.asset.pixelWidth ? 1 : 0)
    }
    private var automaticMedia: [DayPhoto] {
        let sorted = all.sorted { $0.date < $1.date }
        let bestPhoto = sorted.filter { !$0.isVideo }.max { score($0) < score($1) }
        let indices = StoryTiming.automatic(sorted.map {
            .init(date: $0.date, lat: $0.coordinate.latitude, lon: $0.coordinate.longitude,
                  score: $0.id == bestPhoto?.id ? 20 : score($0), burst: $0.asset.burstIdentifier)
        })
        return indices.map { sorted[$0] }
    }
    private var cover: DayPhoto? {
        guard kind == .summary else { return nil }
        let images = media.filter { !$0.isVideo }
        if !automatic, let selected = images.first(where: { $0.id == manualCover }) { return selected }
        return images.max { score($0) < score($1) }
    }
    private var videos: [DayPhoto] { all.filter(\.isVideo) }

    private var media: [DayPhoto] {
        if kind == .single { return videos.filter { $0.id == single } }
        return automatic ? automaticMedia : all.filter { chosen.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if export.hasActivity && (showingExport || export.progress != nil || export.saving || !export.saved) {
                        ExportResult(export: export)
                    } else {
                        choices
                    }
                }
                .padding()
            }
            .navigationTitle("Vidéo à partager")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fermer") { dismiss() } }
            .sheet(isPresented: $annotating) { AnnotationEditor(annotations: $annotations, first: media.first) }
            .onAppear {
                if single == nil { single = videos.first?.id }
                #if DEBUG
                if UserDefaults.standard.bool(forKey: "demo"), UserDefaults.standard.bool(forKey: "previewFilm") { create() }
                #endif
            }
            .onChange(of: export.hasActivity, initial: true) {
                if !export.hasActivity { showingExport = false }
                else if export.progress != nil || export.saving { showingExport = true }
            }
        }
    }

    @ViewBuilder private var choices: some View {
        Picker("Type de vidéo", selection: $kind) {
            Text("Résumé de la journée").tag(StoryVideo.Kind.summary)
            Text("Vidéo enrichie").tag(StoryVideo.Kind.single)
        }
        .pickerStyle(.segmented)

        if kind == .summary {
            Picker("Montage", selection: $automatic) {
                Text("Automatique").tag(true)
                Text("Je choisis").tag(false)
            }.pickerStyle(.segmented)
            if !PhotoLibrary.isAllowed {
                Button("Afficher mes photos de ce jour") {
                    Task {
                        if await PhotoLibrary.request() {
                            discovered = PhotoLibrary.photos(during: track).filter { !extra.contains($0) }
                        }
                    }
                }
            }
        }
        let shown = kind == .summary ? (automatic ? [] : library) : library.filter(\.isVideo)
        let added = kind == .summary ? (automatic ? [] : extra) : extra.filter(\.isVideo)
        PhotosPicker(selection: $picked, matching: kind == .summary ? .any(of: [.images, .videos]) : .videos,
                     photoLibrary: .shared()) {
            Label("Ajouter depuis la galerie", systemImage: "photo.badge.plus").frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.bordered)
        .onChange(of: picked) { addPicked() }
        if kind == .summary {
            Text("30 à 60 secondes · Jusqu’à 16 moments répartis sur la journée").font(.subheadline.bold())
            HStack {
                Text("Photos et vidéos (\(media.count))").font(.headline)
                Spacer()
                if !automatic && !chosen.isEmpty {
                    Button("Effacer la sélection") { chosen.removeAll(); manualCover = nil }.font(.caption)
                }
            }
            if media.count > 16 {
                Text("Gardez 16 éléments maximum pour le montage court.").foregroundStyle(.orange)
            } else if media.isEmpty {
                Text("Sans photo ni vidéo, le résumé montre la carte et vos chiffres.").font(.footnote).foregroundStyle(.secondary)
            } else if let cover {
                coverPicker(cover)
            }
        } else if videos.isEmpty {
            Text("Aucune vidéo prise pendant vos heures de ski.").foregroundStyle(.secondary)
        }
        if !added.isEmpty {
            Text("Depuis la galerie").font(.subheadline.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 8) {
                ForEach(added) { cell($0) }
            }
        }
        ForEach(PhotoHour.group(shown)) { hour in
            HStack {
                Text(hour.label).font(.subheadline.bold())
                Spacer()
                if kind == .summary {
                    let all = hour.photos.allSatisfy { chosen.contains($0.id) }
                    Button(all ? String(localized: "Retirer l'heure") : String(localized: "Toute l'heure")) {
                        if all { chosen.subtract(hour.photos.map(\.id)) } else { chosen.formUnion(hour.photos.map(\.id)) }
                    }
                    .font(.subheadline)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 8) {
                ForEach(hour.photos) { cell($0) }
            }
        }

        if kind == .summary && !runs.isEmpty { relives }

        Button {
            annotating = true
        } label: {
            Label("Annoter (texte, dessin)", systemImage: "pencil.and.scribble").frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.bordered)

        if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        Text("Enregistrement automatique dans Photos. Retrouvez la dernière vidéo dans le Journal.")
            .font(.footnote).foregroundStyle(.secondary)
        Button { create() } label: {
            Label("Créer la vidéo", systemImage: "film").frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .disabled(track.points.count < 2 || media.count > 16 || (kind == .single && media.isEmpty))
    }

    private var relives: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $reliving) { Label("Descentes en 3D", systemImage: "figure.skiing.downhill").font(.headline) }
            if reliving {
                Text("Le meilleur moment de chaque descente choisie, rejoué dans le décor du jeu. Trois au maximum. Gardez Skiomigo ouvert pendant leur création.").font(.footnote)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(runs.enumerated()), id: \.element.id) { number, run in
                            let on = (picks ?? suggested).contains(run.id)
                            Button {
                                var next = picks ?? suggested
                                if next.remove(run.id) == nil, next.count < 3 { next.insert(run.id) }
                                picks = next
                            } label: {
                                VStack {
                                    Text("Descente \(number + 1)").font(.subheadline.bold())
                                    Text(verbatim: "\(Format.speed(run.maxSpeed)) km/h").font(.caption).monospacedDigit()
                                }.padding(.horizontal, 12).frame(minHeight: 48)
                                    .foregroundStyle(on ? Alpine.ink : Color.primary).background(on ? Alpine.lime : Theme.snow, in: .rect(cornerRadius: 12))
                            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
            }
        }.padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
    }

    private func coverPicker(_ current: DayPhoto) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Photo de couverture", systemImage: "photo.fill").font(.headline)
            if automatic {
                Text("Priorité aux selfies et aux favoris. Les prises trop proches sont regroupées.").font(.footnote)
            } else {
                Text("Touchez une photo pour ouvrir la vidéo avec elle.").font(.footnote)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(automatic ? media : media.filter { !$0.isVideo }) { item in
                        Button {
                            if !item.isVideo {
                                if automatic { chosen = Set(media.map(\.id)); automatic = false }
                                manualCover = item.id
                            }
                        } label: {
                            PhotoThumbnail(photo: item, side: 82)
                                .overlay {
                                    if current.id == item.id {
                                        RoundedRectangle(cornerRadius: 10).strokeBorder(Alpine.lime, lineWidth: 4)
                                    }
                                }
                                .overlay(alignment: .topTrailing) {
                                    if current.id == item.id {
                                        Image(systemName: "star.circle.fill").foregroundStyle(Alpine.ink, Alpine.lime).padding(5)
                                    }
                                }
                        }.disabled(item.isVideo).accessibilityLabel(Text(item.date, style: .time))
                        .accessibilityAddTraits(current.id == item.id ? .isSelected : [])
                    }
                }
            }
        }.padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
    }

    private func cell(_ item: DayPhoto) -> some View {
        let selected = kind == .summary ? chosen.contains(item.id) : single == item.id
        return Button {
            if kind == .single {
                single = item.id
            } else if chosen.remove(item.id) == nil {
                chosen.insert(item.id)
            }
        } label: {
            PhotoThumbnail(photo: item)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Alpine.ink, Alpine.lime)
                        .padding(4)
                }
                .overlay(alignment: .bottomTrailing) {
                    Text(item.date, format: .dateTime.hour().minute())
                        .font(.caption2.bold()).foregroundStyle(.white).shadow(radius: 3).padding(5)
                }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func addPicked() {
        guard !picked.isEmpty else { return }
        let identifiers = picked.compactMap(\.itemIdentifier)
        picked = []
        Task {
            if PhotoLibrary.status == .notDetermined { _ = await PhotoLibrary.request() }
            let found = PhotoLibrary.picked(identifiers, day: track)
            // Accès limité : les éléments non autorisés restent illisibles.
            error = found.count < identifiers.count
                ? String(localized: "Autorisez l'accès à toutes les photos dans Réglages pour les ajouter.") : nil
            if kind == .summary && !found.isEmpty { automatic = false }
            for item in found {
                if !all.contains(item) { extra.append(item) }
                if kind == .summary { chosen.insert(item.id) } else if item.isVideo { single = item.id }
            }
        }
    }

    private func create() {
        let hero = cover?.asset
        let clips = media.filter { !automatic || kind != .summary || $0.id != hero?.localIdentifier }
        let maker = StoryVideo(kind: kind, track: track, media: clips, resortName: resort?.name, annotations: annotations, cover: hero,
                               relives: relived.map { ReliveFilm.Clip(segment: $0, map: resort.map { pistes.map(for: $0) }, style: avatar, sky: sky, seconds: relived.count > 1 ? 6 : 8) })
        error = nil
        if export.saved { export.clear() }
        showingExport = true
        export.create(maker)
    }
}
