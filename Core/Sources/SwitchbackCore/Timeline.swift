import Foundation

/// A song laid out beat by beat. Songs loop, so distances wrap around the end.
public struct Timeline: Sendable {
    public struct Beat: Hashable, Sendable {
        public let chord: String
        /// Chord that comes after the next switch.
        public let next: String
        /// Beats until that switch, counting this one.
        public let toNext: Int
        public let sinceSwitch: Int
        public let bar: Int
        public let beatInBar: Int
    }
    /// One stretch of the same chord.
    public struct Segment: Hashable, Sendable {
        public let chord: String, start: Int, length: Int
    }
    public let beatsPerBar: Int
    public let beats: [Beat]
    public let segments: [Segment]
    public let melody: [MelodyNote]
    public var length: Int { beats.count }
    /// How many chord switches happen in one time through, including the one at the loop point.
    public let switches: Int

    public init(_ song: Song) {
        let m = max(1, song.beatsPerBar)
        beatsPerBar = m
        var ch: [String] = [], mel: [MelodyNote] = []
        for (i, bar) in song.bars.enumerated() {
            let k = bar.chords.isEmpty ? ["A"] : bar.chords
            for b in 0..<m { ch.append(k[min(k.count - 1, b * k.count / m)]) }
            mel += Melody.parse(bar.melody, at: Double(i * m)).notes
        }
        if ch.isEmpty { ch = Array(repeating: "A", count: m) }
        if !song.pickup.isEmpty {
            let len = Melody.parse(song.pickup, at: 0).end
            mel += Melody.parse(song.pickup, at: -len).notes
        }
        let n = ch.count
        let changes = ch.contains { $0 != ch[0] }
        var out: [Beat] = []
        for i in 0..<n {
            var a = 1, s = 0
            if changes {
                while ch[(i + a) % n] == ch[i] { a += 1 }
                while ch[(i - s - 1 + 2 * n) % n] == ch[i] { s += 1 }
            } else { a = .max; s = i }
            out.append(Beat(chord: ch[i], next: changes ? ch[(i + a) % n] : ch[i], toNext: a, sinceSwitch: s, bar: i / m, beatInBar: i % m))
        }
        beats = out
        melody = mel
        switches = out.filter { $0.toNext == 1 }.count
        var seg: [Segment] = []
        for (i, c) in ch.enumerated() {
            if let l = seg.last, l.chord == c { seg[seg.count - 1] = Segment(chord: c, start: l.start, length: l.length + 1) }
            else { seg.append(Segment(chord: c, start: i, length: 1)) }
        }
        segments = seg
    }

    public func beat(_ i: Int) -> Beat { beats[((i % length) + length) % length] }
    public func switchesPerMinute(bpm: Int) -> Double { Double(switches * bpm) / Double(length) }

    /// How many beats before a switch to start moving. Short chords get less warning.
    public func lead(for b: Beat, wanted: Int) -> Int {
        guard b.toNext != .max else { return 0 }
        return min(wanted, max(1, b.toNext + b.sinceSwitch - 1))
    }
    public func isMoving(_ b: Beat, lead: Int) -> Bool { b.toNext <= self.lead(for: b, wanted: lead) }

    public enum Strum: String, Codable, CaseIterable, Sendable {
        case bar, beat, change
        public var label: String { switch self { case .bar: "Once per bar"; case .beat: "Every beat"; case .change: "Once per switch" } }
    }
    public func strums(_ i: Int, style: Strum, lead: Int) -> Bool {
        let b = beat(i)
        if b.sinceSwitch == 0 || i == 0 { return true }
        if isMoving(b, lead: lead) { return false }
        switch style { case .beat: return true; case .bar: return b.beatInBar == 0; case .change: return false }
    }
}
