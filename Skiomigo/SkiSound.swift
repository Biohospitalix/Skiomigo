import AVFoundation
import os

/// Neige, vent, signaux et musique, calculés sur l'appareil. Le son part même en
/// mode silencieux : il se coupe dans les réglages du jeu. La musique déjà lancée
/// par le joueur continue.
@MainActor final class SkiSound {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let mix = OSAllocatedUnfairLock(initialState: SnowVoice.Mix())
    private var connected = false
    private var loop: AVAudioPCMBuffer?
    private var composing = false
    var music = true { didSet { if engine.isRunning { tune() } } }

    private static var format: AVAudioFormat? { AVAudioFormat(standardFormatWithSampleRate: 44100,channels: 1) }

    func start() {
        if !connected {
            guard let format = Self.format else { return }
            let node = Self.source(mix,rate: 44100,format: format)
            engine.attach(node)
            engine.attach(player)
            engine.connect(node,to: engine.mainMixerNode,format: format)
            engine.connect(player,to: engine.mainMixerNode,format: format)
            connected = true
        }
        if !engine.isRunning {
            try? AVAudioSession.sharedInstance().setCategory(.playback,options: .mixWithOthers)
            try? engine.start()
        }
        tune()
    }

    /// Lancer la boucle, sauf si le joueur écoute déjà sa propre musique.
    private func tune() {
        guard music, !AVAudioSession.sharedInstance().isOtherAudioPlaying else { player.pause(); return }
        guard let loop else { compose(); return }
        guard engine.isRunning, !player.isPlaying else { return }
        player.volume = 0.5
        if !scheduled {
            player.scheduleBuffer(loop,at: nil,options: .loops)
            scheduled = true
        }
        player.play()
    }
    private var scheduled = false

    private func compose() {
        guard !composing else { return }
        composing = true
        Task { [weak self] in
            let samples = await Task.detached(priority: .userInitiated) { SkiMusic.render() }.value
            guard let self, let format = Self.format,
                  let buffer = AVAudioPCMBuffer(pcmFormat: format,frameCapacity: AVAudioFrameCount(samples.count)),
                  let channel = buffer.floatChannelData?[0] else { return }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!,count: samples.count) }
            loop = buffer
            if engine.isRunning { tune() }
        }
    }

    func stop() {
        mix.withLock { $0.wind = 0; $0.glide = 0; $0.carve = 0; $0.scrape = 0; $0.motor = 0; $0.strain = 0 }
        player.pause()
        engine.pause()
    }

    func update(speed: Double, carve: Double, brake: Double, airborne: Bool, fallen: Bool) {
        let pace = Float(min(1,max(0,(speed-2)/24)))
        let snow: Float = airborne || fallen ? 0 : 1
        mix.withLock {
            $0.wind = 0.05+pace*pace*0.85
            $0.glide = snow*(0.15+0.85*pace)
            $0.carve = snow*Float(min(1,max(0,carve)))*(0.3+0.7*pace)
            $0.scrape = snow*Float(min(1,max(0,brake)))*(0.35+0.65*pace)
        }
    }

    /// Dameuse : moteur, et fraise qui râpe la neige.
    func drive(rpm: Double, strain: Double, work: Double) {
        mix.withLock { $0.motor = Float(rpm); $0.strain = Float(strain); $0.scrape = Float(work); $0.wind = 0.04 }
    }

    func chime(_ frequency: Float) { mix.withLock { $0.tone = frequency; $0.chimes += 1 } }
    func land(_ strength: Double) { guard engine.isRunning else { return }; mix.withLock { $0.thud = Float(min(1,max(0.35,strength))); $0.thuds += 1 } }
    func crash() { guard engine.isRunning else { return }; mix.withLock { $0.falls += 1 } }

    // Exécuté sur le fil audio, sans accès à l'acteur principal.
    nonisolated private static func source(_ mix: OSAllocatedUnfairLock<SnowVoice.Mix>, rate: Float, format: AVAudioFormat) -> AVAudioSourceNode {
        var voice = SnowVoice(rate: rate), current = SnowVoice.Mix()
        return AVAudioSourceNode(format: format) { _,_,count,list in
            if let latest = mix.withLockIfAvailable({ $0 }) { current = latest }
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            for i in 0..<Int(count) {
                let sample = voice.next(current)
                for buffer in buffers { buffer.mData?.assumingMemoryBound(to: Float.self)[i] = sample }
            }
            return noErr
        }
    }
}
