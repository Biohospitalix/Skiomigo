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

    private var all: [DayPhoto] { photos + extra }
    private var videos: [DayPhoto] { all.filter(\.isVideo) }

    private var media: [DayPhoto] {
        kind == .summary ? all.filter { chosen.contains($0.id) } : videos.filter { $0.id == single }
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
                // Au départ, une douzaine de médias répartis sur toute la journée.
                if chosen.isEmpty {
                    let step = max(1, (photos.count + 11) / 12)
                    chosen = Set(stride(from: 0, to: photos.count, by: step).map { photos[$0].id })
                }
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

        let shown = kind == .summary ? photos : photos.filter(\.isVideo)
        let added = kind == .summary ? extra : extra.filter(\.isVideo)
        PhotosPicker(selection: $picked, matching: kind == .summary ? .any(of: [.images, .videos]) : .videos,
                     photoLibrary: .shared()) {
            Label("Ajouter depuis la galerie", systemImage: "photo.badge.plus").frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.bordered)
        .onChange(of: picked) { addPicked() }
        if kind == .summary {
            Text("Photos et vidéos (\(chosen.count))").font(.headline)
            Text("Sans photo ni vidéo, le résumé montre la carte et vos chiffres.")
                .font(.footnote).foregroundStyle(.secondary)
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
            .disabled(track.points.count < 2 || (kind == .single && media.isEmpty))
        }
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
            for item in found {
                if !all.contains(item) { extra.append(item) }
                if kind == .summary { chosen.insert(item.id) } else if item.isVideo { single = item.id }
            }
        }
    }

    private func create() {
        let maker = StoryVideo(kind: kind, track: track, media: media, resortName: resort?.name, annotations: annotations)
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
