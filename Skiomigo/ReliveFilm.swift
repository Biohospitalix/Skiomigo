import AVFoundation
import SceneKit
import UIKit

/// Passage d'une descente filmé dans le décor du jeu, image par image et sans écran.
struct ReliveFilm {
    /// Ce qu'il faut filmer. `start` nul : le passage le plus rapide.
    struct Clip {
        let segment: Segment
        let map: ResortMap?
        let style: SkiStyle
        let sky: SkiSky
        var start: Double? = nil
        var seconds = 7.0
        var rate = 1.0
    }
    let url: URL
    let start: Date
    let rate, seconds: Double
    var asset: AVAsset { AVURLAsset(url: url) }

    private static let fps = 30

    /// Nil si la trace ou le relief ne permettent pas de montrer cette descente.
    static func make(_ clip: Clip, track: DayTrack, progress: @escaping @Sendable (Double) -> Void) async throws -> ReliveFilm? {
        guard let relive = SkiRelive(points: track.points, run: clip.segment, map: clip.map),
              let world = await SkiWorld.relive(relive, lifts: clip.map?.lifts ?? []) else { return nil }
        try Task.checkCancellation()
        let span = min(relive.duration, clip.seconds * clip.rate), seconds = span / clip.rate
        guard seconds > 1.5 else { return nil }
        let from = min(clip.start ?? relive.highlight(span), relive.duration - span)

        let url = URL.temporaryDirectory.appendingPathComponent("relive-" + UUID().uuidString + ".mp4")
        var finished = false
        defer { if !finished { try? FileManager.default.removeItem(at: url) } }
        let size = StoryVideo.size
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 18_000_000],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? StoryVideo.Failure() }
        writer.startSession(atSourceTime: .zero)

        let camera = ReliveCamera(world: world, sky: clip.sky)
        let count = Int(seconds * Double(fps))
        // Deux secondes d'élan pour que la caméra, la posture et les traces soient en place.
        for step in -60..<0 {
            let time = from + Double(step) / Double(fps) * clip.rate
            if time >= 0 { camera.set(relive.round(at: time, style: clip.style, playing: true)) }
        }
        for step in 0..<count {
            try Task.checkCancellation()
            try await foreground()
            let image = autoreleasepool {
                camera.set(relive.round(at: from + Double(step) / Double(fps) * clip.rate, style: clip.style, playing: true))
                return camera.image(at: Double(step) / Double(fps), size: size)
            }
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? StoryVideo.Failure() }
                try await Task.sleep(for: .milliseconds(5))
            }
            guard let pool = adaptor.pixelBufferPool, let buffer = StoryVideo.draw(pool: pool, { _ in image.draw(in: CGRect(origin: .zero, size: size)) }),
                  adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(step), timescale: CMTimeScale(fps)))
            else { throw writer.error ?? StoryVideo.Failure() }
            if step % 10 == 0 { progress(Double(step) / Double(count)) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? StoryVideo.Failure() }
        finished = true
        return ReliveFilm(url: url, start: relive.state(at: from).date, rate: clip.rate, seconds: seconds)
    }

    /// Attendre le retour de l'app à l'écran : en arrière-plan, l'image serait noire.
    private static func foreground() async throws {
        while await MainActor.run(body: { UIApplication.shared.applicationState == .background }) {
            try await Task.sleep(for: .milliseconds(400))
        }
    }
}

/// Le même décor et la même caméra qu'à l'écran, rendus dans une image.
private final class ReliveCamera {
    private let world: SkiWorld, sky: SkiSky, rig = SkiShot.Rig(), scene: SCNScene
    private let renderer = SCNRenderer(device: nil, options: nil)

    init(world: SkiWorld, sky: SkiSky) {
        self.world = world
        self.sky = sky
        scene = SkiShot(world: world, round: SkiRound(), sky: sky).build(rig)
        renderer.scene = scene
        renderer.pointOfView = rig.camera
    }

    func set(_ round: SkiRound) {
        SkiShot(world: world, round: round, sky: sky).update(rig, scene)
        SCNTransaction.flush()
    }

    func image(at time: Double, size: CGSize) -> UIImage {
        renderer.snapshot(atTime: time, with: size, antialiasingMode: .multisampling2X)
    }
}

extension SkiWorld {
    /// Décor d'une descente enregistrée, avec les vraies remontées du domaine.
    static func relive(_ relive: SkiRelive, lifts: [Piste]) async -> SkiWorld? {
        let facts = (try? await LiftFacts.load()) ?? [:]
        return SkiWorld(course: relive.course, lifts: lifts, facts: facts, marking: (relive.title, relive.course.difficulty))
    }
}
