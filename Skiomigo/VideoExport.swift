import AVKit
import Photos
import SwiftUI

/// Un seul export à la fois, indépendant de la présentation de l’éditeur.
@MainActor @Observable
final class VideoExport {
    static let shared = VideoExport()
    private static let directory = URL.applicationSupportDirectory.appendingPathComponent("VideoExport")
    private static let file = directory.appendingPathComponent("Skiomigo.mp4")
    private static let marker = directory.appendingPathComponent("saved")
    private(set) var progress: Double?
    private(set) var saving = false
    private(set) var saved = false
    private(set) var video: URL?
    private(set) var error: String?
    var hasActivity: Bool { progress != nil || video != nil || error != nil }
    private var task: Task<Void, Never>?
    private var lease = UIBackgroundTaskIdentifier.invalid
    private var generation = UUID()

    private init() {
        if FileManager.default.fileExists(atPath: Self.file.path) {
            video = Self.file
            saved = FileManager.default.fileExists(atPath: Self.marker.path)
        }
    }

    private func begin() {
        lease = UIApplication.shared.beginBackgroundTask(withName: "Skiomigo") { [weak self] in
            self?.end()
        }
    }

    private func end() {
        guard lease != .invalid else { return }
        UIApplication.shared.endBackgroundTask(lease)
        lease = .invalid
    }

    func create(_ maker: StoryVideo) {
        guard task == nil, video == nil else { return }
        error = nil
        progress = 0
        let id = UUID()
        generation = id
        task = Task {
            defer { progress = nil; task = nil; end() }
            // Demander l’autorisation pendant que l’app est visible.
            let allowed = await permission()
            guard !Task.isCancelled else { return }
            begin()
            do {
                let rendering = Task.detached(priority: .userInitiated) {
                    try await maker.render { value in
                        Task { @MainActor in
                            if self.generation == id && self.progress != nil { self.progress = value }
                        }
                    }
                }
                let url = try await withTaskCancellationHandler {
                    try await rendering.value
                } onCancel: { rendering.cancel() }
                defer { try? FileManager.default.removeItem(at: url) }
                try Task.checkCancellation()
                var directory = Self.directory
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
                try? FileManager.default.removeItem(at: Self.marker)
                try FileManager.default.moveItem(at: url, to: Self.file)
                video = Self.file
                progress = nil
                if allowed { await save() }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    func cancel() { if progress != nil { task?.cancel() } }

    private func permission() async -> Bool {
        if PhotoLibrary.isAllowed { return true }
        return await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized
    }

    func retrySave() {
        guard task == nil, !saved, video != nil else { return }
        task = Task {
            defer { task = nil; end() }
            if await permission() {
                begin()
                await save()
            } else if let url = URL(string: UIApplication.openSettingsURLString) {
                await UIApplication.shared.open(url)
            }
        }
    }

    private func save() async {
        guard let video, !saved else { return }
        saving = true
        defer { saving = false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: video, options: nil)
            }
            saved = true
            try? Data().write(to: Self.marker, options: .atomic)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func clear() {
        guard task == nil else { return }
        if video != nil {
            do { try FileManager.default.removeItem(at: Self.directory) }
            catch { self.error = error.localizedDescription; return }
        }
        video = nil
        error = nil
        saved = false
    }
}

struct ExportResult: View {
    let export: VideoExport
    var inJournal = false
    @State private var player: AVPlayer?
    @State private var confirm = false
    var body: some View {
        VStack(spacing: 14) {
            if let progress = export.progress {
                ProgressView("Création de la vidéo…", value: progress)
                Button("Annuler") { export.cancel() }
            }
            if let video = export.video {
                VideoPlayer(player: player)
                    .aspectRatio(9 / 16, contentMode: .fit)
                    .frame(maxWidth: .infinity).frame(height: 410)
                    .clipShape(.rect(cornerRadius: 14))
                    .onAppear { player = AVPlayer(url: video); player?.play() }
                    .onDisappear { player?.pause(); player = nil }
                if export.saving {
                    ProgressView("Enregistrement dans Photos…")
                } else if export.saved {
                    Label("Vidéo enregistrée dans Photos", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Text("Vidéo conservée dans le Journal uniquement. Vérifiez l’accès à Photos et l’espace disponible.")
                    Button("Enregistrer dans Photos") { export.retrySave() }
                }
                ShareLink(item: video) {
                    Label("Partager", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 34)
                }.buttonStyle(.borderedProminent)
                Text("Choisissez Instagram, Facebook ou TikTok dans la feuille de partage. La carte montre où vous avez skié.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let error = export.error { Text(error).foregroundStyle(.red) }
            if export.progress == nil && !export.saving {
                Button {
                    if export.video != nil && !export.saved { confirm = true }
                    else { player?.pause(); export.clear() }
                } label: {
                    if inJournal && export.video != nil { Text("Retirer du Journal") }
                    else { Text("Modifier") }
                }.confirmationDialog("Supprimer la vidéo non enregistrée ?", isPresented: $confirm, titleVisibility: .visible) {
                    Button("Supprimer", role: .destructive) { player?.pause(); export.clear() }
                }
            }
        }
    }
}
