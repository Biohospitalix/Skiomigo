// Alpsmigo · core/outings/apple/OutingPhotos.swift · modifier la source commune.
#if os(iOS)
import SwiftUI
import CoreLocation
import Photos

/// Photos et vidéos de la pellicule prises entre le début et la fin de la sortie.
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

    static func during(_ start: Date, _ end: Date) -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@", start as NSDate, end as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        return options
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
    static func photos(during day: any OutingPhotoTrack) -> [DayPhoto] {
        guard isAllowed, let first = day.points.first, let last = day.points.last else { return [] }
        let options = during(first.time.addingTimeInterval(-600), last.time.addingTimeInterval(600))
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
    static func picked(_ identifiers: [String], day: any OutingPhotoTrack) -> [DayPhoto] {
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

    static func image(_ asset: PHAsset, size: CGSize, allowNetwork: Bool = true) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            // Les originaux peuvent être dans iCloud.
            options.isNetworkAccessAllowed = allowNetwork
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

#endif
