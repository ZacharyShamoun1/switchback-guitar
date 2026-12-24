import Foundation

/// A chord shape. Strings run low to high: index 0 is the thickest string, index 5 the thinnest.
public struct Chord: Hashable, Identifiable, Sendable {
    public let name: String
    /// Fret per string. nil means don't play it, 0 means open.
    public let frets: [Int?]
    /// Finger per string (1 index, 2 middle, 3 ring, 4 pinky).
    public let fingers: [Int?]
    /// Pitch classes the chord is built from, root first (0 is C).
    public let tones: [Int]
    public let say: String

    public var id: String { name }

    /// Open strings as MIDI notes in standard tuning.
    public static let openStrings = [40, 45, 50, 55, 59, 64]
    public static let stringNames = ["E", "A", "D", "G", "B", "E"]
    public static let stringLabels = ["6th string (thickest)", "5th string", "4th string", "3rd string", "2nd string", "1st string (thinnest)"]

    /// Sounding MIDI notes with the string each one is on.
    public var notes: [(string: Int, midi: Int)] {
        frets.enumerated().compactMap { i, f in f.map { (i, Chord.openStrings[i] + $0) } }
    }
    public var midi: [Int] { notes.map(\.midi) }

    /// Which string and fret a finger sits on.
    public func position(of finger: Int) -> (string: Int, fret: Int)? {
        for (s, f) in fingers.enumerated() where f == finger { return (s, frets[s] ?? 0) }
        return nil
    }

    /// What to strum, in words.
    public var strumTip: String {
        let first = frets.firstIndex { $0 != nil } ?? 0
        switch first {
        case 0: return "Strum all six strings for \(name)."
        case 1: return "Strum \(name) from the 5th string down. Skip the thickest string."
        default: return "Strum only the thinnest four strings for \(name)."
        }
    }

    public static func == (a: Chord, b: Chord) -> Bool { a.name == b.name }
    public func hash(into h: inout Hasher) { h.combine(name) }
}

public enum ChordBook {
    private static func make(_ name: String, _ frets: String, _ fingers: String, _ tones: [Int], _ say: String) -> Chord {
        Chord(name: name,
              frets: frets.map { $0 == "x" ? nil : Int(String($0)) },
              fingers: fingers.map { $0 == "-" ? nil : Int(String($0)) },
              tones: tones, say: say)
    }

    /// In the order most beginner courses teach them.
    public static let all: [Chord] = [
        make("A", "x02220", "--213-", [9, 1, 4], "A major"),
        make("D", "xx0232", "---132", [2, 6, 9], "D major"),
        make("E", "022100", "-231--", [4, 8, 11], "E major"),
        make("Am", "x02210", "--231-", [9, 0, 4], "A minor"),
        make("Em", "022000", "-23---", [4, 7, 11], "E minor"),
        make("Dm", "xx0231", "---231", [2, 5, 9], "D minor"),
        make("C", "x32010", "-32-1-", [0, 4, 7], "C major"),
        make("G", "320003", "21---3", [7, 11, 2], "G major"),
        make("Fmaj7", "xx3210", "--321-", [5, 9, 0, 4], "F major seven"),
        make("A7", "x02020", "--2-3-", [9, 1, 4, 7], "A seven"),
        make("D7", "xx0212", "---213", [2, 6, 9, 0], "D seven"),
        make("E7", "020100", "-2-1--", [4, 8, 11, 2], "E seven"),
        make("G7", "320001", "32---1", [7, 11, 2, 5], "G seven"),
        make("B7", "x21202", "-213-4", [11, 3, 6, 9], "B seven"),
        make("Cadd9", "x32030", "-21-3-", [0, 4, 7, 2], "C add nine"),
    ]
    private static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
    public static func chord(_ name: String) -> Chord? { byName[name] }
}

/// Two chords in a fixed order, so A to D and D to A share one score.
public struct ChordPair: Hashable, Codable, Identifiable, Sendable {
    public let first: String
    public let second: String
    public init(_ a: String, _ b: String) {
        let order = ChordBook.all.map(\.name)
        let ia = order.firstIndex(of: a) ?? .max, ib = order.firstIndex(of: b) ?? .max
        (first, second) = ia <= ib ? (a, b) : (b, a)
    }
    public var id: String { first + "-" + second }
    public var label: String { "\(first) and \(second)" }
}

/// Plain directions for getting from one shape to the next.
public enum SwitchGuide {
    static let fingerNames = [1: "Index", 2: "Middle", 3: "Ring", 4: "Pinky"]
    static let ordinals = ["thickest string", "5th string", "4th string", "3rd string", "2nd string", "thinnest string"]

    public static func steps(from a: Chord, to b: Chord) -> [String] {
        guard a != b else { return [] }
        var stay: [String] = [], slide: [String] = [], move: [String] = [], add: [String] = [], lift: [String] = []
        for f in 1...4 {
            let n = fingerNames[f]!
            switch (a.position(of: f), b.position(of: f)) {
            case let (p?, q?) where p == q:
                stay.append("\(n) stays down.")
            case let (p?, q?) where p.string == q.string:
                let d = q.fret - p.fret, c = abs(d) == 1 ? "one fret" : "\(abs(d)) frets"
                slide.append("\(n) slides \(d > 0 ? "up" : "back") \(c).")
            case let (_?, q?):
                move.append("\(n) moves to the \(ordinals[q.string]), fret \(q.fret).")
            case let (nil, q?):
                add.append("\(n) goes on the \(ordinals[q.string]), fret \(q.fret).")
            case (_?, nil):
                lift.append("\(n) lifts off.")
            default: break
            }
        }
        // Three fingers moving together as one shape is the easiest way to think about it.
        if stay.isEmpty, slide.isEmpty, add.isEmpty, lift.isEmpty, let d = sharedShift(a, b) {
            return ["Keep the shape. Move all your fingers one string \(d > 0 ? "thinner" : "thicker")."]
        }
        return stay + slide + move + add + lift
    }

    static func sharedShift(_ a: Chord, _ b: Chord) -> Int? {
        var shift: Int?
        for f in 1...4 {
            guard let p = a.position(of: f), let q = b.position(of: f) else { continue }
            guard p.fret == q.fret else { return nil }
            let d = q.string - p.string
            if let s = shift, s != d { return nil }
            shift = d
        }
        return shift.flatMap { abs($0) == 1 ? $0 : nil }
    }
}
