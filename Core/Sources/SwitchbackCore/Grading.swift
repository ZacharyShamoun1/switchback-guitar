import Foundation

/// Follows a song while listening, and notes how each switch went.
public struct SongGrader: Sendable {
    public enum Result: String, Codable, Sendable { case onTime, late, missed }
    public struct Mark: Hashable, Sendable {
        public let segment: Int, chord: String, result: Result
        /// Seconds after the beat the chord was heard.
        public let delay: Double?
    }
    public private(set) var marks: [Mark] = []
    let timeline: Timeline
    private var active: Int?, streak = 0, done = false, heard = false
    /// The microphone hears a chord a little after it's strummed. This is how much to forgive.
    public var allowance = 0.45

    public init(_ t: Timeline) { timeline = t }

    /// Segment number counting through every loop.
    func segment(at beat: Double) -> (index: Int, start: Double, chord: String) {
        let loop = Int((beat / Double(timeline.length)).rounded(.down)), inside = beat - Double(loop * timeline.length)
        let i = timeline.segments.lastIndex { Double($0.start) <= inside } ?? 0
        return (loop * timeline.segments.count + i, Double(loop * timeline.length + timeline.segments[i].start), timeline.segments[i].chord)
    }

    public mutating func add(_ r: ChordListener.Reading, beat: Double, secondsPerBeat: Double) {
        guard beat >= 0 else { return }
        let s = segment(at: beat)
        if s.index != active {
            closeOut()
            active = s.index; streak = 0; done = false; heard = false
        }
        if r.level > 0.0035 { heard = true }
        guard !done else { return }
        streak = r.chord == s.chord ? streak + 1 : 0
        if streak >= 2 {
            let delay = (beat - s.start) * secondsPerBeat
            marks.append(Mark(segment: s.index, chord: s.chord, result: delay <= allowance + 0.25 * secondsPerBeat ? .onTime : .late, delay: delay))
            done = true
        }
    }
    private mutating func closeOut() {
        guard let a = active, !done else { return }
        marks.append(Mark(segment: a, chord: timeline.segments[a % timeline.segments.count].chord, result: .missed, delay: nil))
    }
    public func count(_ r: Result) -> Int { marks.filter { $0.result == r }.count }
    /// The chord that goes wrong most, when there's enough to say.
    public var trouble: String? {
        var bad: [String: Int] = [:]
        for m in marks where m.result != .onTime { bad[m.chord, default: 0] += 1 }
        guard let w = bad.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), w.value >= 2 else { return nil }
        return w.key
    }
}

/// Waits for the right chord before moving on. No timing pressure.
public struct WaitMode: Sendable {
    public private(set) var position = 0
    public private(set) var hits = 0
    let chords: [String]
    private var streak = 0
    public init(_ t: Timeline) { chords = t.segments.map(\.chord) }
    public var chord: String { chords[position % chords.count] }
    public var next: String { chords[(position + 1) % chords.count] }
    /// Position inside the song, for drawing.
    public var segment: Int { position % chords.count }
    @discardableResult public mutating func add(_ r: ChordListener.Reading) -> Bool {
        guard r.chord == chord else { if r.chord != nil { streak = 0 }; return false }
        streak += 1
        guard streak >= 2 else { return false }
        advance(); hits += 1
        return true
    }
    public mutating func advance() { position += 1; streak = 0 }
}
