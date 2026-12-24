import AVFoundation
import Observation
import SwitchbackCore

enum AudioMode { case play, listen, playAndListen, besideMusic }

enum AudioSetup {
    static func activate(_ mode: AudioMode) throws {
        let s = AVAudioSession.sharedInstance()
        switch mode {
        case .play: try s.setCategory(.playback, mode: .default)
        // Measurement mode turns off the voice processing that would squash a guitar.
        case .listen: try s.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        case .playAndListen: try s.setCategory(.playAndRecord, mode: .measurement, options: [.allowBluetoothA2DP])
        case .besideMusic: try s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        }
        try s.setActive(true)
    }
    static func release() { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }

    static var headphones: Bool {
        let private_: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { private_.contains($0.portType) }
    }
}

/// Renders audio away from the main thread and keeps the string sounds it has already made.
actor Studio {
    static let shared = Studio()
    static let rate = 44_100.0
    private let synth = Synth(rate: Studio.rate)

    func render(_ s: Song, bpm: Int, options: BandOptions) -> RenderedSong { SongRenderer.render(s, bpm: bpm, options: options, synth: synth) }
    func bar(bpm: Double, beats: Int, clicks: Int) -> [Float] { SongRenderer.metronomeBar(bpm: bpm, beats: beats, clicks: clicks, synth: synth) }
    func strum(_ c: Chord) -> [Float] { SongRenderer.strum(c, synth: synth) }
    func string(_ midi: Int) -> [Float] { synth.pluck(midi) }
    func beep(high: Bool) -> [Float] { synth.blip(high ? 1500 : 900, high ? 0.3 : 0.1, 0.5) }
}

/// Plays prepared audio with sample-accurate timing.
@MainActor
final class Speaker {
    private var engine = AVAudioEngine()
    private var node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: Studio.rate, channels: 1)!
    private(set) var running = false
    /// Called when a phone call, alarm or unplugged headphones ends playback.
    var onInterrupt: (() -> Void)?
    private var watchers: [NSObjectProtocol] = []

    init() {
        let c = NotificationCenter.default
        watchers.append(c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            if began { MainActor.assumeIsolated { self?.interrupted() } }
        })
        watchers.append(c.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            let gone = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            if gone { MainActor.assumeIsolated { self?.interrupted() } }
        })
    }
    deinit { watchers.forEach(NotificationCenter.default.removeObserver) }
    private func interrupted() { if running { stop(); onInterrupt?() } }

    func start() throws {
        stop()
        // A fresh engine picks up whatever the current audio route is.
        engine = AVAudioEngine(); node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
        running = true
    }
    func play() { if running { node.play() } }
    func queue(_ x: [Float], loops: Bool = false) {
        guard let b = buffer(x) else { return }
        node.scheduleBuffer(b, at: nil, options: loops ? .loops : [])
    }
    func stop() {
        guard running else { return }
        running = false
        node.stop(); engine.stop()
    }
    private func buffer(_ x: [Float]) -> AVAudioPCMBuffer? {
        guard !x.isEmpty, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(x.count)) else { return nil }
        b.frameLength = AVAudioFrameCount(x.count)
        x.withUnsafeBufferPointer { p in b.floatChannelData![0].update(from: p.baseAddress!, count: x.count) }
        return b
    }
    /// Frames the player has actually heard so far, allowing for speaker or Bluetooth delay.
    var heardFrames: Double? {
        guard running, let t = node.lastRenderTime, t.isSampleTimeValid, let p = node.playerTime(forNodeTime: t) else { return nil }
        var f = Double(p.sampleTime) / p.sampleRate
        if t.isHostTimeValid {
            f += min(0.15, max(-0.15, AVAudioTime.seconds(forHostTime: mach_absolute_time()) - AVAudioTime.seconds(forHostTime: t.hostTime)))
        }
        return (f - AVAudioSession.sharedInstance().outputLatency) * Studio.rate
    }
}

/// One-off sounds: hearing a chord, a string, or a beep.
@MainActor
final class OneShot {
    static let shared = OneShot()
    private let speaker = Speaker()
    private func play(_ x: [Float], mode: AudioMode?) {
        do {
            if let mode { try AudioSetup.activate(mode) }
            try speaker.start(); speaker.queue(x); speaker.play()
        } catch {}
    }
    func chord(_ c: Chord) { Task { play(await Studio.shared.strum(c), mode: .play) } }
    func string(_ midi: Int, mode: AudioMode? = .play) { Task { play(await Studio.shared.string(midi), mode: mode) } }
    /// Keeps the current audio setup, so it can beep while the microphone is on.
    func beep(high: Bool) { Task { play(await Studio.shared.beep(high: high), mode: nil) } }
    func stop() { speaker.stop() }
}

/// Microphone input. The callback runs on a background queue.
final class Mic: @unchecked Sendable {
    enum Problem: LocalizedError {
        case denied, unavailable
        var errorDescription: String? {
            switch self {
            case .denied: "Switchback can't hear you. Turn on the microphone in Settings, under Apps, then Switchback."
            case .unavailable: "The microphone isn't available right now. Another app may be using it."
            }
        }
    }
    private var engine: AVAudioEngine?
    private let queue = DispatchQueue(label: "switchback.mic", qos: .userInteractive)

    static func allowed() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    func start(mode: AudioMode = .listen, _ handler: @escaping @Sendable (_ samples: [Float], _ rate: Double) -> Void) async throws {
        stop()
        guard await Mic.allowed() else { throw Problem.denied }
        try AudioSetup.activate(mode)
        let e = AVAudioEngine(), input = e.inputNode, f = input.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { throw Problem.unavailable }
        let rate = f.sampleRate, q = queue
        input.installTap(onBus: 0, bufferSize: 2048, format: f) { b, _ in
            guard let c = b.floatChannelData else { return }
            let x = Array(UnsafeBufferPointer(start: c[0], count: Int(b.frameLength)))
            q.async { handler(x, rate) }
        }
        e.prepare()
        do { try e.start() } catch { input.removeTap(onBus: 0); throw Problem.unavailable }
        engine = e
    }
    func stop() {
        guard let e = engine else { return }
        engine = nil
        e.inputNode.removeTap(onBus: 0); e.stop()
    }
    deinit { stop() }
}

/// Microphone plus chord recognition. Readings arrive on the main thread.
@MainActor
final class ChordEar {
    private let mic = Mic()
    private final class Box: @unchecked Sendable { var listener: ChordListener? }

    func start(_ chords: [String], mode: AudioMode = .listen, _ onReading: @escaping @MainActor (ChordListener.Reading) -> Void) async throws {
        let box = Box()
        try await mic.start(mode: mode) { x, rate in
            if box.listener == nil { box.listener = ChordListener(rate: rate, candidates: chords) }
            let r = box.listener!.feed(x)
            if !r.isEmpty { Task { @MainActor in r.forEach(onReading) } }
        }
    }
    func stop() { mic.stop() }
}

/// Microphone plus single-string pitch.
@MainActor
final class PitchEar {
    private let mic = Mic()
    private final class Box: @unchecked Sendable { var finder: PitchFinder?; var ring: [Float] = []; var fresh = 0 }

    func start(_ onPitch: @escaping @MainActor (PitchFinder.Pitch?) -> Void) async throws {
        let box = Box()
        try await mic.start { x, rate in
            if box.finder == nil { box.finder = PitchFinder(rate: rate) }
            box.ring += x; box.fresh += x.count
            guard box.fresh >= 2048, box.ring.count >= 4096 else { return }
            box.ring.removeFirst(box.ring.count - 4096); box.fresh = 0
            let p = box.finder!.find(box.ring)
            Task { @MainActor in onPitch(p) }
        }
    }
    func stop() { mic.stop() }
}
