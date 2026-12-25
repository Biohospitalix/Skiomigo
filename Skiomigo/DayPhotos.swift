import AVKit
import CoreLocation
import Photos
import SwiftUI

/// Photos et vidéos de la pellicule prises entre le début et la fin du ski.
/// Elles restent dans Photos : rien n'est copié ni envoyé.
struct DayPhoto: Identifiable, Hashable {
    let asset: PHAsset
    let date: Date
    let coordinate: CLLocationCoordinate2D
    var selfie = false
    var id: String { asset.localIdentifier }
    var isVideo: Bool { asset.mediaType == .video }

    static func == (a: DayPhoto, b: DayPhoto) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum PhotoLibrary {
    static var status: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }
    static var isAllowed: Bool { status == .authorized || status == .limited }

    static func request() async -> Bool {
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return isAllowed
    }

    // Utiliser le classement local de Photos, sans analyser les visages.
    private static func selfies(_ options: PHFetchOptions) -> Set<String> {
        guard let album = PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum, subtype: .smartAlbumSelfPortraits, options: nil).firstObject else { return [] }
        var ids = Set<String>()
        PHAsset.fetchAssets(in: album, options: options).enumerateObjects { asset, _, _ in
            ids.insert(asset.localIdentifier)
        }
        return ids
    }

    /// Prises entre le premier et le dernier relevé de la journée, à 10 minutes près.
    /// Sans position dans le fichier, on prend celle de la trace à cette heure.
    static func photos(during day: DayTrack) -> [DayPhoto] {
        guard isAllowed, let first = day.points.first, let last = day.points.last else { return [] }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@",
                                        first.time.addingTimeInterval(-600) as NSDate,
                                        last.time.addingTimeInterval(600) as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        var result: [DayPhoto] = []
        let ids = selfies(options)
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
            guard let date = asset.creationDate, !asset.mediaSubtypes.contains(.photoScreenshot) else { return }
            let point = day.points[day.index(at: date)]
            let coordinate = asset.location?.coordinate
                ?? CLLocationCoordinate2D(latitude: point.lat, longitude: point.lon)
            result.append(DayPhoto(asset: asset, date: date, coordinate: coordinate, selfie: ids.contains(asset.localIdentifier)))
        }
        return result
    }

    /// Médias choisis à la main dans la galerie, quelle que soit leur date.
    static func picked(_ identifiers: [String], day: DayTrack) -> [DayPhoto] {
        var result: [DayPhoto] = []
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "localIdentifier IN %@", identifiers)
        let ids = selfies(options)
        PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil).enumerateObjects { asset, _, _ in
            guard let date = asset.creationDate, !day.points.isEmpty else { return }
            let point = day.points[day.index(at: date)]
            let coordinate = asset.location?.coordinate
                ?? CLLocationCoordinate2D(latitude: point.lat, longitude: point.lon)
            result.append(DayPhoto(asset: asset, date: date, coordinate: coordinate, selfie: ids.contains(asset.localIdentifier)))
        }
        return result
    }

    static func image(_ asset: PHAsset, size: CGSize) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            // Les originaux peuvent être dans iCloud.
            options.isNetworkAccessAllowed = true
            let request = PHImageManager.default().requestImage(
                for: asset, targetSize: size, contentMode: .aspectFit, options: options
            ) { image, info in
                if let image { continuation.yield(image) }
                if info?[PHImageResultIsDegradedKey] as? Bool != true { continuation.finish() }
            }
            continuation.onTermination = { _ in PHImageManager.default().cancelImageRequest(request) }
        }
    }
}

struct PhotoThumbnail: View {
    let photo: DayPhoto
    var side: CGFloat = 96
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemBackground)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .frame(width: side, height: side)
            .clipShape(.rect(cornerRadius: 10))
            .overlay(alignment: .bottomLeading) {
                if photo.isVideo { Image(systemName: "play.fill").foregroundStyle(.white).padding(6) }
            }
            .task(id: photo.id) {
                for await next in PhotoLibrary.image(photo.asset, size: CGSize(width: side * 3, height: side * 3)) {
                    image = next
                }
            }
    }
}

struct PhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    let photos: [DayPhoto]
    @State var current: String

    var body: some View {
        NavigationStack {
            TabView(selection: $current) {
                ForEach(photos) { PhotoPage(photo: $0, active: $0.id == current).tag($0.id) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(.black)
            .navigationTitle(photos.first { $0.id == current }?.date.formatted(date: .omitted, time: .shortened) ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fermer") { dismiss() } }
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
    }
}

private struct PhotoPage: View {
    let photo: DayPhoto
    let active: Bool
    @State private var image: UIImage?
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
            } else if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            if photo.isVideo {
                let options = PHVideoRequestOptions()
                options.isNetworkAccessAllowed = true
                PHImageManager.default().requestPlayerItem(forVideo: photo.asset, options: options) { item, _ in
                    guard let item else { return }
                    Task { @MainActor in player = AVPlayer(playerItem: item) }
                }
            } else {
                for await next in PhotoLibrary.image(photo.asset, size: CGSize(width: 2000, height: 2000)) {
                    image = next
                }
            }
        }
        .onChange(of: active) { if !active { player?.pause() } }
        .onDisappear { player?.pause() }
    }
}

/// Bandeau des photos de la journée, avec la demande d'accès.
struct DayPhotosSection: View {
    let photos: [DayPhoto]
    let reload: () -> Void
    @State private var opened: DayPhoto?
    /// Nil : toutes les heures.
    @State private var hour: Date?

    private var hours: [PhotoHour] { PhotoHour.group(photos) }
    private var shown: [DayPhoto] { hours.first { $0.id == hour }?.photos ?? photos }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Photos de la journée").font(.headline)
            if PhotoLibrary.status == .notDetermined {
                Button("Afficher mes photos de ce jour", systemImage: "photo.on.rectangle") {
                    Task {
                        _ = await PhotoLibrary.request()
                        reload()
                    }
                }
                .buttonStyle(.bordered)
            } else if !PhotoLibrary.isAllowed {
                Text("Autorisez l'accès aux photos dans Réglages pour les voir ici.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if photos.isEmpty {
                Text("Aucune photo ni vidéo prise pendant vos heures de ski.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                if hours.count > 1 {
                    ScrollView(.horizontal) {
                        HStack {
                            chip(String(localized: "Tout"), nil)
                            ForEach(hours) { chip("\($0.label) (\($0.photos.count))", $0.id) }
                        }
                    }
                }
                ScrollView(.horizontal) {
                    LazyHStack {
                        ForEach(shown) { photo in
                            Button { opened = photo } label: { PhotoThumbnail(photo: photo) }
                        }
                    }
                }
                .frame(height: 96)
            }
            if PhotoLibrary.status == .limited {
                Text("Accès limité : seules les photos autorisées dans Réglages apparaissent.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .sheet(item: $opened) { PhotoViewer(photos: shown, current: $0.id) }
    }

    private func chip(_ title: String, _ value: Date?) -> some View {
        Button(title) { hour = value }
            .buttonStyle(.bordered)
            .tint(hour == value ? .accentColor : .gray)
            .accessibilityAddTraits(hour == value ? .isSelected : [])
    }
}

/// Les médias d'une même heure.
struct PhotoHour: Identifiable {
    let id: Date
    let photos: [DayPhoto]
    var label: String { id.formatted(.dateTime.hour()) }

    static func group(_ photos: [DayPhoto]) -> [PhotoHour] {
        Dictionary(grouping: photos) { Calendar.current.dateInterval(of: .hour, for: $0.date)?.start ?? $0.date }
            .map { PhotoHour(id: $0.key, photos: $0.value) }
            .sorted { $0.id < $1.id }
    }
}
