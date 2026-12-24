import SwiftUI
import SwitchbackCore

@MainActor @Observable
final class PlayerModel {
    enum Mode: String, CaseIterable, Identifiable {
        case band, wait, recording
        var id: String { rawValue }
        var label: String { switch self { case .band: "Band"; case .wait: "Wait for me"; case .recording: "Real song" } }
    }
    enum Phase { case idle, loading, playing }
    enum Source: String, CaseIterable, Identifiable {
        case appleMusic, other
        var id: String { rawValue }
        var label: String { self == .appleMusic ? "Apple Music" : "Another app" }
    }

    let song: Song, timeline: Timeline, store: Store
    var mode: Mode = .band { didSet { if mode != oldValue { stop(); problem = nil; grades = nil } } }
    var source: Source = .appleMusic { didSet { if source != oldValue { stop(); problem = nil } } }
    private(set) var phase: Phase = .idle
    var problem: String?
    var bpm: Int { didSet { store.log.tempos[song.id] = bpm } }

    // Scoring, with headphones on
    var scoring = false
    private(set) var grades: SongGrader?
    // Wait mode
    private(set) var wait: WaitMode
    private(set) var hearing: String?
    // Real song
    private(set) var map: BeatMap?
    private(set) var taps: [Double] = []

    @ObservationIgnored private let speaker = Speaker()
    @ObservationIgnored private let recording = RecordingPlayer()
    @ObservationIgnored private let ear = ChordEar()
    @ObservationIgnored private var rendered: RenderedSong?
    @ObservationIgnored private var started: Date?
    @ObservationIgnored private var run = 0

    init(song: Song, store: Store) {
        self.song = song; self.store = store
        timeline = Timeline(song); wait = WaitMode(Timeline(song))
        bpm = store.log.tempos[song.id] ?? song.bpm
        speaker.onInterrupt = { [weak self] in self?.stop() }
        recording.onEnd = { [weak self] in self?.stop() }
        #if DEBUG
        if Demo.beat != nil { phase = .playing }
        #endif
    }

    var playing: Bool { phase == .playing }
    var track: PracticeLog.Track? {
        get { store.log.tracks[song.id] }
        set { stop(); if newValue?.id != track?.id { store.log.maps[song.id] = nil }; store.log.tracks[song.id] = newValue }
    }
    private var mapKey: String { source == .appleMusic ? song.id : "other-" + song.id }
    var savedMap: BeatMap? { store.log.maps[mapKey] }

    /// Where we are in the song, in beats. Negative during the count-in, nil when there's nothing to show yet.
    var position: Double? {
        #if DEBUG
        if let b = Demo.beat { return b }
        #endif
        guard playing else { return nil }
        switch mode {
        case .band: return speaker.heardFrames.flatMap { f in rendered?.beat(atFrame: f) }
        case .wait: return Double(timeline.segments[wait.segment].start)
        case .recording: return map.flatMap { m in clock.map { max(0, m.beat(at: $0) + padding(m)) } }
        }
    }
    /// The first tap may land mid-song. Whole loops are added so the position never goes below zero.
    private func padding(_ m: BeatMap) -> Double { Double(timeline.length * 64) }
    private var clock: Double? { source == .appleMusic ? recording.time : RecordingPlayer.now }

    // MARK: Start and stop

    func toggle() { phase == .idle ? start() : stop() }

    func start() {
        problem = nil; grades = nil; run += 1
        let r = run
        phase = .loading
        Task {
            do {
                switch mode {
                case .band: try await startBand(r)
                case .wait: try await startWait(r)
                case .recording: try await startRecording(r)
                }
                guard r == run else { return }
                started = Date(); phase = .playing
            } catch {
                guard r == run else { return }
                stop(); problem = error.localizedDescription
            }
        }
    }

    private func startBand(_ r: Int) async throws {
        let mix = await Studio.shared.render(song, bpm: bpm, options: store.log.band)
        guard r == run else { return }
        let score = scoring && AudioSetup.headphones
        if score {
            var g = SongGrader(timeline); g.allowance = 0.45
            grades = g
            try await ear.start(song.chordNames, mode: .playAndListen) { [weak self] reading in
                guard let self, let p = self.position else { return }
                self.grades?.add(reading, beat: p, secondsPerBeat: 60 / Double(self.bpm))
            }
            guard r == run else { ear.stop(); return }
        } else { try AudioSetup.activate(.play) }
        rendered = mix
        try speaker.start()
        speaker.queue(mix.intro); speaker.queue(mix.loop, loops: true)
        speaker.play()
    }

    private func startWait(_ r: Int) async throws {
        wait = WaitMode(timeline); hearing = nil
        try await ear.start(song.chordNames) { [weak self] reading in
            guard let self, self.playing else { return }
            self.hearing = reading.chord
            self.wait.add(reading)
        }
        if r != run { ear.stop() }
    }

    private func startRecording(_ r: Int) async throws {
        taps = []; map = source == .appleMusic ? savedMap : nil
        if source == .appleMusic {
            guard let t = track else { throw RecordingPlayer.Problem.cannotPlay }
            try await recording.play(t)
            if r != run { recording.stop() }
        } else { try? AudioSetup.activate(.besideMusic) }
    }

    func stop() {
        guard phase != .idle else { return }
        run += 1
        if let p = position, playing {
            let through = mode == .wait ? wait.hits >= timeline.segments.count
                : mode == .recording ? Date().timeIntervalSince(started ?? Date()) > 60 : p >= Double(timeline.length)
            if through { store.finished(song) }
        }
        store.practiced(since: started)
        started = nil; phase = .idle; hearing = nil; taps = []
        speaker.stop(); recording.stop(); ear.stop()
        AudioSetup.release()
    }

    func skip() { wait.advance() }

    // MARK: Lining up with a recording

    func tap() {
        guard playing, map == nil, let t = clock else { return }
        if source == .other, let s = savedMap {
            setMap(BeatMap(time: t, secondsPerBeat: s.secondsPerBeat)); return
        }
        if let l = taps.last, t - l > 2.6 { taps = [] }
        taps.append(t)
        if taps.count == 8 {
            let m = BeatMap(taps: taps)
            taps = []
            if let m { problem = nil; setMap(m) } else { problem = "Those taps were too uneven to follow. Try eight more, right on the beat." }
        }
    }
    private func setMap(_ m: BeatMap?) { map = m; store.log.maps[mapKey] = m }
    private func change(_ f: (inout BeatMap) -> Void) { if var m = map { f(&m); setMap(m) } }

    func shift(beats: Double) { change { $0.shift(beats: beats) } }
    func shift(seconds: Double) { change { $0.shift(seconds: seconds) } }
    func scale(_ k: Double) { if let t = clock { change { $0.scale(k, at: t) } } }
    /// Jumps to the next chord in the pattern, keeping the beat.
    func nextChord() {
        guard let p = position else { return }
        let b = timeline.beat(Int(p.rounded(.down)))
        shift(beats: Double(b.toNext == .max ? 0 : b.toNext + b.sinceSwitch))
    }
    func markStart() { if let t = clock { change { $0.mark(songBeat: 0, length: timeline.length, at: t) } } }
    func forgetSync() { stop(); store.log.maps[mapKey] = nil; map = nil }
    var firstChordOnce: Bool { timeline.segments.filter { $0.chord == timeline.segments[0].chord }.count == 1 }
}
