import AVFoundation
import MapKit
import Photos
import UIKit
import VideoToolbox

/// Vidéo verticale (1080 × 1920) où les photos et vidéos de la journée sont en avant,
/// avec la vitesse du moment et la carte en surimpression.
struct StoryVideo {
    enum Kind {
        /// Toute la journée : extraits, meilleure descente et bilan.
        case summary
        /// Une seule vidéo, entière, enrichie.
        case single
        /// Une descente rejouée dans le décor du jeu.
        case relive
    }

    let kind: Kind
    let track: DayTrack
    let media: [DayPhoto]
    let resortName: String?
    let annotations: StoryAnnotations
    var cover: PHAsset? = nil
    /// Passages rejoués en 3D.
    var relives: [ReliveFilm.Clip] = []

    static let size = CGSize(width: 1080, height: 1920)
    private static let fps = 30
    private static let bounds = CGRect(origin: .zero, size: size)

    struct Failure: LocalizedError {
        var errorDescription: String? { String(localized: "La vidéo n'a pas pu être créée. Vérifiez le réseau (fond de carte) et réessayez.") }
    }

    private enum Part {
        case title
        case photo(PHAsset, Date, Double)
        case stat(String, String, Double)
        case clip(AVAsset, CMTimeRange, Date)
        case run(Segment)
        /// Film en 3D, heure du début et accélération.
        case relive(AVAsset, Date, Double, Double)
        case outro

        var seconds: Double {
            switch self {
            case .title: 3
            case let .photo(_, _, duration), let .stat(_, _, duration): duration
            case let .clip(_, range, _): range.duration.seconds
            case .run: 6
            case let .relive(_, _, _, duration): duration
            case .outro: 4
            }
        }
    }

    private struct MiniMap {
        let image: UIImage
        let line: [CGPoint]
    }

    /// Le son d'un extrait, à replacer au bon moment.
    private struct Sound {
        let asset: AVAsset
        let range: CMTimeRange
        let at: CMTime
    }

    // MARK: Montage

    private func parts(_ films: [ReliveFilm]) async throws -> [Part] {
        var list: [Part] = []
        if kind == .relive { return films.map { .relive($0.asset, $0.start, $0.rate, $0.seconds) } + [.outro] }
        let ordered = media.sorted { $0.date < $1.date }
        let indices = kind == .single ? Array(ordered.indices) : StoryTiming.selection(ordered.count)
        let slot = StoryTiming.slot(indices.count)
        for index in indices {
            try Task.checkCancellation()
            let item = ordered[index]
            if item.isVideo {
                guard let asset = await Self.asset(item.asset),
                      let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0 else { throw Failure() }
                let length = kind == .single ? duration : min(duration, slot)
                let start = kind == .single ? 0 : highlight(from: item.date, duration: duration, length: length)
                list.append(.clip(asset, CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                                     duration: CMTime(seconds: length, preferredTimescale: 600)),
                                  item.date.addingTimeInterval(start)))
            } else {
                // Décoder une seule photo à la fois, même pour une journée entière.
                list.append(.photo(item.asset, item.date, min(3.5, slot)))
            }
        }
        guard kind == .summary else { return list }
        // La descente la plus rapide, à sa place dans la journée.
        if let best = track.segments.filter({ $0.kind == .run }).max(by: { $0.maxSpeed < $1.maxSpeed }) {
            let time = track.points[best.start].time
            let index = list.firstIndex { part in
                switch part {
                case let .photo(_, date, _), let .clip(_, _, date): date > time
                default: false
                }
            } ?? list.count
            list.insert(.run(best), at: index)
        }
        for film in films {
            let index = list.firstIndex { part in
                switch part {
                case let .photo(_, date, _), let .clip(_, _, date), let .relive(_, date, _, _): date > film.start
                case let .run(segment): track.points[segment.start].time > film.start
                default: false
                }
            } ?? list.count
            list.insert(.relive(film.asset, film.start, film.rate, film.seconds), at: index)
        }
        let runs = track.segments.filter { $0.kind == .run }
        let beat = StoryTiming.beat(content: list.reduce(0) { $0 + $1.seconds })
        let stats: [Part] = [
            .stat(String(localized: "Distance à ski"), Format.kilometers(runs.reduce(0) { $0 + $1.distance }) + " km", beat),
            .stat(String(localized: "Dénivelé skié"), Format.meters(runs.reduce(0) { $0 + $1.vertical }) + " m", beat),
            .stat(String(localized: "Descentes"), String(runs.count), beat),
            .stat(String(localized: "Altitude max"), Format.meters(track.points.map(\.alt).max() ?? 0) + " m", beat)
        ]
        let n = list.count
        for i in stats.indices.reversed() {
            list.insert(stats[i], at: ((i + 1) * n + 2) / 5)
        }
        return [.title] + list + [.outro]
    }

    /// Le moment le plus rapide de la vidéo, d'après la trace.
    private func highlight(from date: Date, duration: Double, length: Double) -> Double {
        var best = (start: 0.0, speed: -1.0)
        for start in stride(from: 0.0, through: max(0, duration - length), by: 1) {
            let speed = stride(from: 0.0, to: length, by: 1)
                .compactMap { moment(date.addingTimeInterval(start + $0))?.speed }
                .reduce(0, +)
            if speed > best.speed { best = (start, speed) }
        }
        return best.start
    }

    private static func asset(_ asset: PHAsset) async -> AVAsset? {
        await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { asset, _, _ in
                continuation.resume(returning: asset)
            }
        }
    }

    // MARK: Position à un instant

    private struct Moment {
        var index: Int
        var share: Double
        var speed: Double
        var altitude: Double
    }

    /// Nil si rien n'était enregistré à cet instant.
    private func moment(_ time: Date) -> Moment? {
        let points = track.points
        guard points.count > 1, time >= points[0].time, time <= points[points.count - 1].time else { return nil }
        let index = track.index(at: time)
        let next = min(index + 1, points.count - 1)
        let gap = points[next].time.timeIntervalSince(points[index].time)
        guard gap <= 30 else { return nil }
        let share = gap > 0 ? min(1, max(0, time.timeIntervalSince(points[index].time) / gap)) : 0
        return Moment(index: index, share: share,
                      speed: points[index].speed + (points[next].speed - points[index].speed) * share,
                      altitude: points[index].alt + (points[next].alt - points[index].alt) * share)
    }

    /// Cache local au montage : une photo est répétée sur plusieurs dizaines d’images.
    private final class StopLookup {
        private lazy var pistes = PisteStore()
        private var last: (index: Int, name: String?)?

        func name(at moment: Moment, in points: [TrackPoint]) -> String? {
            let index = min(moment.index + (moment.share >= 0.5 ? 1 : 0), points.count - 1)
            if let last, last.index == index { return last.name }
            let point = points[index]
            let name = pistes.nameAtStop(lat: point.lat, lon: point.lon)
            last = (index, name)
            return name
        }
    }

    // MARK: Rendu

    func render(progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let stops = StopLookup()
        // Les images en 3D d'abord : le système interdit la carte graphique en arrière-plan.
        var films: [ReliveFilm] = []
        defer { for film in films { try? FileManager.default.removeItem(at: film.url) } }
        for (index, clip) in relives.enumerated() {
            let share = 0.6 / Double(relives.count)
            if let film = try await ReliveFilm.make(clip, track: track, progress: { progress((Double(index) + $0) * share) }) { films.append(film) }
        }
        let done = relives.isEmpty ? 0 : 0.6
        if kind == .relive && films.isEmpty { throw Failure() }
        let parts = try await parts(films)
        try Task.checkCancellation()
        guard !parts.isEmpty, track.points.count > 1 else { throw Failure() }
        let coordinates = track.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let mini = try await snapshot(coordinates, size: CGSize(width: 320, height: 320), line: 7)
        let full = try await snapshot(coordinates, size: Self.size, line: 10)
        var runMap = full
        for case let .run(segment) in parts {
            runMap = try await snapshot(Array(coordinates[segment.start...segment.end]), size: Self.size, line: 10, room: 1.9)
        }
        let notes = annotations.image(size: Self.size)
        let total = parts.reduce(0) { $0 + $1.seconds }

        let silent = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: silent) }
        let writer = try AVAssetWriter(outputURL: silent, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(Self.size.width),
            AVVideoHeightKey: Int(Self.size.height),
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(Self.size.width),
            kCVPixelBufferHeightKey as String: Int(Self.size.height),
        ])
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure() }
        writer.startSession(atSourceTime: .zero)

        var frame = 0
        var sounds: [Sound] = []

        // Les annotations habillent les images, pas les écrans de titre et de bilan.
        func append(annotated: Bool = true, _ content: (CGContext) -> Void) async throws {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? Failure() }
                try await Task.sleep(for: .milliseconds(5))
            }
            guard let pool = adaptor.pixelBufferPool,
                  let buffer = Self.draw(pool: pool, { context in
                      content(context)
                      if annotated { notes?.draw(at: .zero) }
                  }),
                  adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(Self.fps)))
            else { throw writer.error ?? Failure() }
            frame += 1
            if frame % 15 == 0 { progress(min(0.95, done + (1 - done) * Double(frame) / (total * Double(Self.fps)))) }
        }

        for part in parts {
            try Task.checkCancellation()
            let count = max(1, Int(part.seconds * Double(Self.fps)))
            switch part {
            case .title:
                var hero: UIImage?
                if let cover {
                    for await image in PhotoLibrary.image(cover, size: CGSize(width: 2160, height: 2160)) { hero = image }
                    guard hero != nil else { throw Failure() }
                }
                let poster = hero ?? UIImage(named: "AlpinePoster")
                for step in 0..<count {
                    try await append(annotated: media.isEmpty) {
                        drawTitle($0, full, poster, CGFloat(step) / CGFloat(count))
                    }
                }
            case .outro:
                for _ in 0..<count { try await append(annotated: media.isEmpty && cover == nil) { drawOutro($0, full) } }
            case let .run(segment):
                let start = track.points[segment.start].time
                let length = track.points[segment.end].time.timeIntervalSince(start)
                for step in 0..<count {
                    let time = start.addingTimeInterval(length * Double(step) / Double(count))
                    try await append(annotated: false) { drawRun($0, runMap, segment, time) }
                }
            case let .stat(label, value, _):
                for step in 0..<count {
                    try await append(annotated: media.isEmpty && cover == nil) { context in
                        drawStat(context, full, label, value, CGFloat(step) / CGFloat(count))
                    }
                }
            case let .photo(asset, date, _):
                var best: UIImage?
                for await image in PhotoLibrary.image(asset, size: CGSize(width: 2160, height: 2160)) { best = image }
                guard let image = best else { throw Failure() }
                for step in 0..<count {
                    try await append { context in
                        Self.fill(context, image, zoom: 1 + 0.08 * Double(step) / Double(count))
                        overlay(context, mini, stops, date)
                    }
                }
            case let .relive(asset, date, rate, seconds):
                let range = CMTimeRange(start: .zero, duration: CMTime(seconds: seconds, preferredTimescale: 600))
                try await frames(of: asset, in: range) { image, offset in
                    try await append(annotated: kind == .relive) { context in
                        Self.fill(context, image, zoom: 1)
                        overlay(context, mini, stops, date.addingTimeInterval(offset * rate), always: true)
                    }
                }
            case let .clip(asset, range, date):
                let first = frame
                var last: UIImage?
                try await frames(of: asset, in: range) { image, offset in
                    if kind == .summary && frame - first >= count { return }
                    last = image
                    try await append { context in
                        Self.fill(context, image, zoom: 1)
                        overlay(context, mini, stops, date.addingTimeInterval(offset))
                    }
                }
                guard let last else { throw Failure() }
                while kind == .summary && frame - first < count {
                    try await append { context in
                        Self.fill(context, last, zoom: 1)
                        overlay(context, mini, stops, date.addingTimeInterval(range.duration.seconds))
                    }
                }
                let actual = CMTime(value: CMTimeValue(frame - first), timescale: CMTimeScale(Self.fps))
                sounds.append(Sound(asset: asset, range: CMTimeRange(start: range.start, duration: min(actual, range.duration)),
                                    at: CMTime(value: CMTimeValue(first), timescale: CMTimeScale(Self.fps))))
            }
        }
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(Self.fps)))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure() }
        return try await mix(silent, sounds)
    }

    /// Images d'un extrait à 30 par seconde, redressées et ramenées en couleurs standard.
    private func frames(of asset: AVAsset, in range: CMTimeRange,
                        _ body: (UIImage, Double) async throws -> Void) async throws {
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let composition = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(Self.fps))
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = range
        let output = AVAssetReaderVideoCompositionOutput(videoTracks: videoTracks, videoSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        output.videoComposition = composition
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? Failure() }
        defer { reader.cancelReading() }
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            var image: CGImage?
            VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
            guard let image else { continue }
            let offset = CMSampleBufferGetPresentationTimeStamp(sample).seconds - range.start.seconds
            try await body(UIImage(cgImage: image), max(0, offset))
        }
    }

    /// Ajoute le son des extraits aux images.
    private func mix(_ silent: URL, _ sounds: [Sound]) async throws -> URL {
        let url = URL.temporaryDirectory.appendingPathComponent(
            "Skiomigo-" + UUID().uuidString + ".mp4")
        var completed = false
        defer { if !completed { try? FileManager.default.removeItem(at: url) } }
        let picture = AVURLAsset(url: silent)
        let composition = AVMutableComposition()
        let duration = try await picture.load(.duration)
        guard let source = try await picture.loadTracks(withMediaType: .video).first,
              let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw Failure() }
        try video.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: source, at: .zero)
        var audio: AVMutableCompositionTrack?
        for sound in sounds {
            guard let track = try await sound.asset.loadTracks(withMediaType: .audio).first else { continue }
            if audio == nil {
                audio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            }
            let available = try await track.load(.timeRange)
            let usable = sound.range.intersection(available)
            if usable.isValid && !usable.isEmpty {
                try audio?.insertTimeRange(usable, of: track, at: sound.at + (usable.start - sound.range.start))
            }
        }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality)
        else { throw Failure() }
        try await export.export(to: url, as: .mp4)
        try Task.checkCancellation()
        completed = true
        return url
    }

    // MARK: Carte

    private func snapshot(_ coordinates: [CLLocationCoordinate2D], size: CGSize, line width: CGFloat,
                          room: Double = 1.25) async throws -> MiniMap {
        var rect = MKPolyline(coordinates: coordinates, count: coordinates.count).boundingMapRect
        let ratio = size.height / size.width
        let smallest = 700 * MKMapPointsPerMeterAtLatitude(coordinates[0].latitude)
        let breadth = max(rect.width * room, rect.height * room / ratio, smallest)
        // Avec de la marge, le tracé remonte au-dessus du cartouche de vitesse.
        rect = MKMapRect(x: rect.midX - breadth / 2, y: rect.midY - breadth * ratio * (room > 1.5 ? 0.42 : 0.5),
                         width: breadth, height: breadth * ratio)
        let options = MKMapSnapshotter.Options()
        options.mapRect = rect
        options.size = CGSize(width: size.width / 2, height: size.height / 2)
        options.traitCollection = UITraitCollection(displayScale: 2)
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration
        let snapshot = try? await MKMapSnapshotter(options: options).start()
        let line = coordinates.map { coordinate in
            guard let snapshot else {
                let p = MKMapPoint(coordinate)
                return CGPoint(x: (p.x - rect.minX) / rect.width * size.width,
                               y: (p.y - rect.minY) / rect.height * size.height)
            }
            let point = snapshot.point(for: coordinate)
            return CGPoint(x: point.x * 2, y: point.y * 2)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            UIColor(red: 0, green: 0.22, blue: 0.12, alpha: 1).setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
            snapshot?.image.draw(in: CGRect(origin: .zero, size: size))
            Self.stroke(renderer.cgContext, line[...], color: .systemGray, width: width)
        }
        return MiniMap(image: image, line: line)
    }

    // MARK: Dessin

    static func draw(pool: CVPixelBufferPool, _ content: (CGContext) -> Void) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        // Repère de UIKit : origine en haut à gauche.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        content(context)
        UIGraphicsPopContext()
        return buffer
    }

    /// Une image verticale remplit le cadre ; une horizontale est montrée entière sur elle-même assombrie.
    private static func fill(_ context: CGContext, _ image: UIImage, zoom: Double) {
        func draw(_ scale: CGFloat) {
            let fitted = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2,
                                  width: fitted.width, height: fitted.height))
        }
        let cover = max(size.width / image.size.width, size.height / image.size.height)
        if image.size.width / image.size.height < 0.8 {
            draw(cover * zoom)
        } else {
            draw(cover)
            context.setFillColor(UIColor(red: 0, green: 0.145, blue: 0.09, alpha: 1).withAlphaComponent(0.88).cgColor)
            context.fill(bounds)
            draw(min(size.width / image.size.width, size.height / image.size.height) * zoom)
        }
    }

    /// Vitesse et carte par-dessus l'image, « Skiomigo » en bas.
    private func overlay(_ context: CGContext, _ mini: MiniMap, _ stops: StopLookup, _ date: Date, always: Bool = false) {
        context.saveGState()
        defer { context.restoreGState() }
        let shade = UIColor(red: 0, green: 0.11, blue: 0.07, alpha: 0.88)
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [shade.withAlphaComponent(0).cgColor, shade.cgColor] as CFArray, locations: nil) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 980), end: CGPoint(x: 0, y: 1650), options: .drawsAfterEndLocation)
        }
        context.translateBy(x: 20, y: -225)
        let now = moment(date)
        let clock = date.formatted(date: .omitted, time: .shortened)
        if let now {
            let speed = Format.speed(now.speed)
            let altitude = "\(Format.meters(now.altitude)) m"
            if speed == Format.speed(0) && !always {
                Self.text(altitude, size: 130, weight: .heavy, x: 60, y: 1450, centered: false, maxWidth: 480)
                if let name = stops.name(at: now, in: track.points) {
                    Self.text(name, size: 54, weight: .bold, x: 66, y: 1610, centered: false, maxWidth: 470)
                }
                Self.text(clock, size: 38, weight: .semibold, x: 66, y: 1682, centered: false)
            } else {
                Self.text(speed, size: 170, weight: .heavy, x: 60, y: 1430, centered: false)
                Self.text("km/h", size: 46, weight: .bold, x: 66, y: 1620, centered: false)
                Self.text("\(altitude) · \(clock)", size: 38, weight: .semibold, x: 66, y: 1682, centered: false, maxWidth: 470)
            }

            let frame = CGRect(x: 580, y: 1410, width: 320, height: 320)
            context.saveGState()
            if always {
                // Plus petite et à droite, pour ne pas cacher les skis.
                context.translateBy(x: 700, y: 1470)
                context.scaleBy(x: 0.78, y: 0.78)
                context.translateBy(x: -frame.minX, y: -frame.minY)
            }
            context.addPath(CGPath(roundedRect: frame, cornerWidth: 40, cornerHeight: 40, transform: nil))
            context.clip()
            mini.image.draw(in: frame)
            context.translateBy(x: frame.minX, y: frame.minY)
            let here = Self.point(mini.line, now)
            Self.stroke(context, (mini.line[0...now.index] + [here])[...], color: .skiTrace, width: 7)
            Self.dot(context, here, radius: 16)
            context.restoreGState()
        } else {
            Self.text(clock, size: 46, weight: .semibold, x: 66, y: 1682, centered: false)
        }
        Self.brand(y: 440)
    }

    private func drawStat(_ context: CGContext, _ map: MiniMap, _ label: String, _ value: String, _ t: CGFloat) {
        context.saveGState()
        let zoom = 1.04 + t * 0.08
        context.translateBy(x: 540 * (1 - zoom), y: 960 * (1 - zoom))
        context.scaleBy(x: zoom, y: zoom)
        map.image.draw(at: .zero)
        context.restoreGState()
        context.setFillColor(UIColor(red: 0, green: 0.16, blue: 0.10, alpha: 0.84).cgColor)
        context.fill(Self.bounds)
        let progress = 1 - pow(1 - min(1, t * 4), 3)
        Self.text(label, size: 60, weight: .bold, x: 540, y: 700)
        context.setFillColor(UIColor(red: 0.88, green: 0.99, blue: 0.19, alpha: 1).cgColor)
        context.fill(CGRect(x: 540 - 90 * progress, y: 810, width: 180 * progress, height: 10))
        Self.text(value, size: 174, weight: .black, x: 540, y: 866 + 70 * (1 - progress))
        let end = min(map.line.count, max(2, Int(CGFloat(map.line.count) * t)))
        Self.stroke(context, map.line.prefix(end), color: .white.withAlphaComponent(0.25), width: 5)
        Self.brand(y: 215)
    }

    private func drawTitle(_ context: CGContext, _ map: MiniMap, _ poster: UIImage?, _ t: CGFloat) {
        if let poster {
            Self.fill(context, poster, zoom: 1 + t * 0.09)
            context.setFillColor(UIColor(red: 0, green: 0.13, blue: 0.08, alpha: 0.48).cgColor)
            context.fill(Self.bounds)
        } else { dimmed(context, map) }
        let lift = 65 * pow(max(0, 1 - t * 4), 3)
        Self.text(resortName ?? String(localized: "Ma journée de ski"), size: 126, weight: .black, x: 540, y: 655 + lift)
        if let day = track.points.first?.time {
            Self.text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)), size: 52, weight: .semibold, x: 540, y: 840 + lift)
        }
        Self.brand(y: 215)
    }

    private func drawRun(_ context: CGContext, _ map: MiniMap, _ segment: Segment, _ time: Date) {
        map.image.draw(at: .zero)
        Self.panel(context, CGRect(x: 266, y: 190, width: 548, height: 145))
        let now = moment(time)
        if var local = now {
            local.index = min(max(0, local.index - segment.start), map.line.count - 1)
            let here = Self.point(map.line, local)
            Self.stroke(context, (map.line[0...local.index] + [here])[...], color: .skiTrace, width: 16)
            Self.dot(context, here, radius: 28)
        }
        Self.panel(context, CGRect(x: 110, y: 1020, width: 860, height: 465))
        Self.text(String(localized: "Descente la plus rapide"), size: 49, weight: .bold, x: 540, y: 1055, maxWidth: 790)
        Self.text(Format.speed(segment.maxSpeed), size: 222, weight: .heavy, x: 540, y: 1105)
        Self.text(String(localized: "Vitesse max") + " · km/h", size: 52, weight: .bold, x: 540, y: 1380, maxWidth: 780)
        Self.brand(y: 215)
    }

    private func drawOutro(_ context: CGContext, _ map: MiniMap) {
        dimmed(context, map)
        let runs = kind == .relive ? relives.map(\.segment) : track.segments.filter { $0.kind == .run }
        let lines = [
            "\(Format.speed(runs.map(\.maxSpeed).max() ?? 0)) km/h max",
            String(localized: "\(Format.meters(runs.reduce(0) { $0 + $1.vertical })) m de dénivelé"),
            "\(Format.kilometers(runs.reduce(0) { $0 + $1.distance })) km",
            String(localized: "Descentes : \(runs.count)"),
        ]
        for (row, line) in lines.prefix(kind == .relive ? 3 : 4).enumerated() {
            Self.text(line, size: 80, weight: .heavy, x: 540, y: 640 + CGFloat(row) * 160)
        }
        Self.brand(y: 215)
        Self.text(PisteCredits.map, size: 28, weight: .medium, x: 540, y: 1450)
        Self.text(PisteCredits.sources, size: 28, weight: .medium, x: 540, y: 1490)
        Self.text("openstreetmap.org/copyright", size: 28, weight: .medium, x: 540, y: 1530)
    }

    private func dimmed(_ context: CGContext, _ map: MiniMap) {
        map.image.draw(at: .zero)
        Self.stroke(context, map.line[...], color: .skiTrace, width: 14)
        context.setFillColor(UIColor(red: 0, green: 0.14, blue: 0.08, alpha: 0.76).cgColor)
        context.fill(Self.bounds)
    }

    private static func point(_ line: [CGPoint], _ moment: Moment) -> CGPoint {
        let a = line[moment.index], b = line[min(moment.index + 1, line.count - 1)]
        return CGPoint(x: a.x + (b.x - a.x) * moment.share, y: a.y + (b.y - a.y) * moment.share)
    }

    private static let logo = UIImage(named: "SkiomigoMark")?.withTintColor(
        UIColor(red: 0.885, green: 0.99, blue: 0.19, alpha: 1), renderingMode: .alwaysOriginal)

    private static func brand(y: CGFloat) {
        logo?.draw(in: CGRect(x: 282, y: y - 2, width: 118, height: 90))
        text("Skiomigo", size: 72, weight: .black, x: 600, y: y)
    }

    private static func dot(_ context: CGContext, _ center: CGPoint, radius: CGFloat) {
        context.setFillColor(UIColor.white.cgColor)
        context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        context.setFillColor(UIColor.skiTrace.cgColor)
        context.fillEllipse(in: CGRect(x: center.x, y: center.y, width: 0, height: 0).insetBy(dx: -radius * 0.65, dy: -radius * 0.65))
    }

    private static func panel(_ context: CGContext, _ rect: CGRect) {
        context.setFillColor(UIColor(red: 0, green: 0.15, blue: 0.09, alpha: 0.85).cgColor)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 48, cornerHeight: 48, transform: nil))
        context.fillPath()
    }

    private static func stroke(_ context: CGContext, _ line: ArraySlice<CGPoint>, color: UIColor, width: CGFloat) {
        guard line.count > 1 else { return }
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addLines(between: Array(line))
        context.strokePath()
    }

    /// Texte blanc ombré ; `y` est le haut de la ligne, `x` son centre ou son bord gauche.
    private static func text(_ string: String, size: CGFloat, weight: UIFont.Weight,
                             x: CGFloat, y: CGFloat, centered: Bool = true, maxWidth: CGFloat = 855) {
        var font = UIFont.systemFont(ofSize: size, weight: weight)
        if weight == .black, let italic = font.fontDescriptor.withSymbolicTraits([.traitBold, .traitItalic]) { font = UIFont(descriptor: italic, size: size) }
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.85)
        shadow.shadowBlurRadius = 16
        let natural = (string as NSString).size(withAttributes: [.font: font]).width
        if natural > maxWidth { font = font.withSize(size * maxWidth / natural) }
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white, .shadow: shadow]
        let width = (string as NSString).size(withAttributes: attributes).width
        (string as NSString).draw(at: CGPoint(x: centered ? x - width / 2 : x, y: y), withAttributes: attributes)
    }
}
