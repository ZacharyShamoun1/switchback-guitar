import Foundation

public enum Groove: String, Codable, Sendable, CaseIterable {
    case soft, rock, stomp, country, pop, latin, funk, waltz, reggae
    public var label: String { rawValue.capitalized }
}

/// One bar. Several chords split the bar evenly.
public struct Bar: Codable, Hashable, Sendable {
    public var chords: [String]
    /// A few words to keep your place. Only used for traditional songs.
    public var words: [String]
    /// Tune as note:beats, for example "F#4:1 E4:1". R is a rest.
    public var melody: String

    public init(chords: [String], words: [String] = [], melody: String = "") {
        self.chords = chords; self.words = words; self.melody = melody
    }
    /// "A/D|first half/second half|A4:2 F#4:2"
    init(_ compact: String) {
        let p = compact.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        chords = p[0].split(separator: "/").map(String.init)
        words = p.count > 1 && !p[1].isEmpty ? p[1].split(separator: "/", omittingEmptySubsequences: false).map(String.init) : []
        melody = p.count > 2 ? p[2] : ""
    }
}

public struct Song: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case popular, folk, drill, custom }
    public var id: String
    public var title: String
    public var artist: String
    public var kind: Kind
    public var summary: String
    public var beatsPerBar: Int
    public var bpm: Int
    public var groove: Groove
    /// Fret for the capo when playing with the recording. nil when it won't match.
    public var capo: Int?
    public var recordingNote: String
    /// How to find the first chord by ear in the recording.
    public var listenFor: String
    public var hint: String
    public var pickup: String
    public var bars: [Bar]

    public init(id: String, title: String, artist: String = "", kind: Kind, summary: String = "", beatsPerBar: Int = 4, bpm: Int,
                groove: Groove? = nil, capo: Int? = nil, recordingNote: String = "", listenFor: String = "", hint: String = "",
                pickup: String = "", bars: [Bar]) {
        self.id = id; self.title = title; self.artist = artist; self.kind = kind; self.summary = summary
        self.beatsPerBar = beatsPerBar; self.bpm = bpm; self.groove = groove ?? (beatsPerBar == 3 ? .waltz : .soft)
        self.capo = capo; self.recordingNote = recordingNote; self.listenFor = listenFor; self.hint = hint
        self.pickup = pickup; self.bars = bars
    }

    /// Chords in the order they first appear.
    public var chordNames: [String] {
        var seen: [String] = []
        for c in bars.flatMap(\.chords) where !seen.contains(c) { seen.append(c) }
        return seen
    }
    public var hasMelody: Bool { bars.contains { !$0.melody.isEmpty } }
    /// Whether it makes sense to play along with the recording.
    public var matchesRecording: Bool { !artist.isEmpty && (kind == .custom || capo != nil) }
}

public struct MelodyNote: Hashable, Sendable {
    public let start: Double, midi: Int, beats: Double
}

public enum Melody {
    static let semis: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]

    public static func midi(_ s: some StringProtocol) -> Int? {
        guard let l = s.first, let base = semis[l], let o = s.last?.wholeNumberValue else { return nil }
        return base + (s.contains("#") ? 1 : 0) + 12 * (o + 1)
    }
    /// Parses "F#4:1 R:1" starting at a beat. Returns the notes and where the line ends.
    public static func parse(_ text: String, at start: Double) -> (notes: [MelodyNote], end: Double) {
        var t = start, out: [MelodyNote] = []
        for w in text.split(separator: " ") {
            let p = w.split(separator: ":")
            guard p.count == 2, let len = Double(p[1]) else { continue }
            if let m = midi(p[0]) { out.append(MelodyNote(start: t, midi: m, beats: len)) }
            t += len
        }
        return (out, t)
    }
}
