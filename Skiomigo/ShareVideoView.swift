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
    @State private var progress: Double?
    @State private var task: Task<Void, Never>?
    @State private var video: URL?
    @State private var player: AVPlayer?
    @State private var error: String?

    private var library: [DayPhoto] { discovered.isEmpty ? photos : discovered }
    private var all: [DayPhoto] { library + extra }
    private func score(_ item: DayPhoto) -> Int {
        (item.asset.isFavorite ? 4 : 0) + (item.isVideo ? 0 : 1)
            + (item.asset.pixelHeight > item.asset.pixelWidth ? 1 : 0)
    }
    private var automaticMedia: [DayPhoto] {
        let sorted = all.sorted { $0.date < $1.date }
        var indices = StoryTiming.automatic(scores: sorted.map(score))
        if !indices.isEmpty, indices.allSatisfy({ sorted[$0].isVideo }),
           let photo = sorted.firstIndex(where: { !$0.isVideo }) {
            indices[0] = photo
        }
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
                    if let video, let player {
                        VideoPlayer(player: player)
                            .aspectRatio(9 / 16, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                            .frame(height: 460)
                            .clipShape(.rect(cornerRadius: 14))
                        ShareLink(item: video) {
                            Label("Partager", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.borderedProminent)
                        Text("Choisissez Instagram, Facebook ou TikTok dans la feuille de partage. La carte montre où vous avez skié.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Modifier") {
                            player.pause()
                            try? FileManager.default.removeItem(at: video)
                            (self.video, self.player) = (nil, nil)
                        }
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
            }
            .onDisappear {
                if !annotating {
                    task?.cancel()
                    player?.pause()
                    if let video { try? FileManager.default.removeItem(at: video) }
                }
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

        Button {
            annotating = true
        } label: {
            Label("Annoter (texte, dessin)", systemImage: "pencil.and.scribble").frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.bordered)

        if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        if let progress {
            ProgressView("Création de la vidéo…", value: progress)
            Button("Annuler") { task?.cancel() }
        } else {
            Button {
                create()
            } label: {
                Label("Créer la vidéo", systemImage: "film").frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .disabled(track.points.count < 2 || media.count > 16 || (kind == .single && media.isEmpty))
        }
    }

    private func coverPicker(_ current: DayPhoto) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Photo de couverture", systemImage: "photo.fill").font(.headline)
            if automatic {
                Text("Les favoris et les portraits sont prioritaires pour la couverture.").font(.footnote)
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
        let maker = StoryVideo(kind: kind, track: track, media: media, resortName: resort?.name, annotations: annotations, cover: cover?.asset)
        (progress, error) = (0, nil)
        task = Task {
            do {
                let rendering = Task.detached(priority: .userInitiated) {
                    try await maker.render { value in Task { @MainActor in if progress != nil { progress = value } } }
                }
                let url = try await withTaskCancellationHandler {
                    try await rendering.value
                } onCancel: { rendering.cancel() }
                if Task.isCancelled { try? FileManager.default.removeItem(at: url); return }
                (video, player) = (url, AVPlayer(url: url))
                player?.play()
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            progress = nil
        }
    }
}
