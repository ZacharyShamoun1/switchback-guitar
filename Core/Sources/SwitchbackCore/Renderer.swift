import Foundation

public struct BandOptions: Codable, Hashable, Sendable {
    public var drums = true
    public var bass = true
    public var guitar = true
    public var melody = true
    public var click = false
    /// Double tap sound when it's time to start moving.
    public var cue = true
    public var strum: Timeline.Strum = .bar
    /// Beats of warning before a switch.
    public var lead = 2
    public init() {}
}

/// A song mixed down to audio: a count-in plus the first time through, then a seamless loop.
public struct RenderedSong: Sendable {
    public let rate: Double, bpm: Int
    public let countInBeats: Int, loopBeats: Int
    public let intro: [Float], loop: [Float]
    public var framesPerBeat: Double { rate * 60 / Double(bpm) }
    /// Song position in beats for a number of frames played. Negative during the count-in.
    public func beat(atFrame f: Double) -> Double { f / framesPerBeat - Double(countInBeats) }
}

public enum SongRenderer {
    struct Pattern { let k: String, s: String, h: String, b: String }
    /// Eight half-beats per bar (six in three-time). Bass: b is the root, f is the fifth.
    static func pattern(_ g: Groove) -> Pattern {
        switch g {
        case .rock: Pattern(k: "x...x...", s: "..x...x.", h: "xxxxxxxx", b: "bbbbbbbb")
        case .stomp: Pattern(k: "x.x.x.x.", s: "..x...x.", h: "........", b: "b...b...")
        case .country: Pattern(k: "x...x...", s: "..x...x.", h: "x.xxx.xx", b: "b...f...")
        case .pop: Pattern(k: "x..xx...", s: "..x...x.", h: "x.x.x.x.", b: "b..bb..f")
        case .latin: Pattern(k: "x...x...", s: "......x.", h: "xxxxxxxx", b: "b..fb.f.")
        case .funk: Pattern(k: "x..x..x.", s: "..x...x.", h: "xxxxxxxx", b: "b..b.fb.")
        case .reggae: Pattern(k: "....x...", s: "....x...", h: "x.x.x.x.", b: "b..b.f..")
        case .waltz: Pattern(k: "x.....", s: "..x.x.", h: "x.x.x.", b: "b.....")
        case .soft: Pattern(k: "x...x...", s: "..x...x.", h: "x.x.x.x.", b: "b...f...")
        }
    }
    static func hit(_ p: String, _ i: Int) -> Character {
        let u = Array(p); return u.isEmpty ? "." : u[i % u.count]
    }
    /// Root and fifth in the bass range (E1 to D#2).
    static func bassNotes(_ chord: String) -> (Int, Int) {
        let t = ChordBook.chord(chord)?.tones ?? [9, 1, 4]
        let root = 28 + (t[0] - 4 + 12) % 12
        let fifth = root + 7 > 41 ? root - 5 : root + 7
        return (root, fifth)
    }

    public static func render(_ song: Song, bpm: Int, options o: BandOptions, synth: Synth) -> RenderedSong {
        let t = Timeline(song), rate = synth.rate, fpb = rate * 60 / Double(max(20, bpm)), m = t.beatsPerBar
        let count = m * 2, loopFrames = Int((Double(t.length) * fpb).rounded()), start = Int((Double(count) * fpb).rounded())
        let tail = Int(rate * 3.6)
        var body = [Float](repeating: 0, count: loopFrames + tail)
        var head = [Float](repeating: 0, count: start)

        func mix(_ s: [Float], at beat: Double, gain: Float = 1) {
            let f = Int((beat * fpb).rounded())
            if f < 0 {
                // Pickup notes land in the count-in, and also at the end of the loop.
                let h = start + f
                if h >= 0 { for i in 0..<min(s.count, start - h) { head[h + i] += s[i] * gain } }
                return
            }
            let n = min(s.count, body.count - f)
            guard n > 0 else { return }
            s.withUnsafeBufferPointer { p in body.withUnsafeMutableBufferPointer { q in for i in 0..<n { q[f + i] += p[i] * gain } } }
        }

        let hi = synth.blip(1500, 0.05, 0.4), lo = synth.blip(1000, 0.05, 0.32), tick = synth.blip(2300, 0.04, 0.22)
        for b in 0..<count {
            let s = b % m == 0 ? hi : lo, f = Int((Double(b) * fpb).rounded())
            for i in 0..<min(s.count, start - f) { head[f + i] += s[i] }
        }
        let g = pattern(song.beatsPerBar == 3 ? .waltz : song.groove)
        for i in 0..<t.length {
            let b = t.beats[i], at = Double(i)
            if o.click { mix(b.beatInBar == 0 ? hi : lo, at: at, gain: 0.8) }
            if o.drums {
                if i == 0 { mix(synth.crash, at: 0) }
                for h in 0..<2 {
                    let k = b.beatInBar * 2 + h, u = at + Double(h) / 2
                    if hit(g.k, k) == "x" { mix(synth.kick, at: u) }
                    if hit(g.s, k) == "x" { mix(synth.snare, at: u) }
                    if hit(g.h, k) == "x" { mix(synth.hat, at: u, gain: h == 0 ? 1 : 0.65) }
                }
            }
            if o.bass {
                let (r, f) = bassNotes(b.chord)
                for h in 0..<2 {
                    let k = b.beatInBar * 2 + h, c = hit(g.b, k)
                    guard c != "." else { continue }
                    let busy = hit(g.b, k + 1) != "."
                    mix(synth.bass(c == "f" ? f : r, seconds: 60 / Double(bpm) * (busy ? 0.46 : 0.9)), at: u(at, h), gain: 0.62)
                }
            }
            if o.guitar, t.strums(i, style: o.strum, lead: o.lead), let c = ChordBook.chord(b.chord) {
                for (j, n) in c.midi.enumerated() { mix(synth.pluck(n), at: at + Double(j) * 0.013 * Double(bpm) / 60, gain: 0.34) }
            }
            if o.cue, b.toNext == t.lead(for: b, wanted: o.lead) {
                mix(tick, at: at); mix(tick, at: at + 0.1 * Double(bpm) / 60)
            }
        }
        if o.melody {
            for n in t.melody { mix(synth.lead(n.midi + 12, seconds: max(0.16, n.beats * 60 / Double(bpm) * 0.95)), at: n.start, gain: 0.7) }
        }
        // The loop starts with whatever is still ringing from its own end.
        var loop = Array(body[0..<loopFrames])
        for i in 0..<tail { loop[i % loopFrames] += body[loopFrames + i] }
        var intro = head + body[0..<loopFrames]
        limit(&intro); limit(&loop)
        return RenderedSong(rate: rate, bpm: bpm, countInBeats: count, loopBeats: t.length, intro: intro, loop: loop)
    }
    private static func u(_ at: Double, _ h: Int) -> Double { at + Double(h) / 2 }

    /// Soft ceiling so busy moments never clip.
    static func limit(_ x: inout [Float]) {
        for i in 0..<x.count {
            let a = abs(x[i])
            if a > 0.6 { x[i] = (x[i] < 0 ? -1 : 1) * (0.6 + 0.38 * tanh((a - 0.6) / 0.38)) }
        }
    }

    /// One bar of metronome.
    public static func metronomeBar(bpm: Double, beats: Int, clicks: Int, synth: Synth) -> [Float] {
        let fpb = synth.rate * 60 / bpm
        var out = [Float](repeating: 0, count: Int((fpb * Double(beats)).rounded()))
        let a = synth.blip(1600, 0.05, 0.6), b = synth.blip(1000, 0.05, 0.5), c = synth.blip(720, 0.035, 0.24)
        for k in 0..<(beats * clicks) {
            let s = k == 0 ? a : k % clicks == 0 ? b : c, f = Int((Double(k) * fpb / Double(clicks)).rounded())
            for i in 0..<s.count where f + i < out.count { out[f + i] += s[i] }
        }
        return out
    }
    /// One slow strum, for hearing a chord.
    public static func strum(_ chord: Chord, synth: Synth, gap: Double = 0.03) -> [Float] {
        var out = [Float](repeating: 0, count: Int(synth.rate * 3.6))
        for (j, n) in chord.midi.enumerated() {
            let s = synth.pluck(n), f = Int(Double(j) * gap * synth.rate)
            for i in 0..<s.count where f + i < out.count { out[f + i] += s[i] * 0.42 }
        }
        limit(&out)
        return out
    }
}
