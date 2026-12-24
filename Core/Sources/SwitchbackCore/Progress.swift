import Foundation

public struct Score: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var date: Date, pair: ChordPair, count: Int, heardByMic: Bool
    public init(date: Date, pair: ChordPair, count: Int, heardByMic: Bool) {
        self.date = date; self.pair = pair; self.count = count; self.heardByMic = heardByMic
    }
}

/// Everything the app saves.
public struct PracticeLog: Codable, Sendable, Equatable {
    public var known: [String] = ["A", "D"]
    public var scores: [Score] = []
    /// Times each song was played to the end.
    public var plays: [String: Int] = [:]
    /// Seconds practiced, by day.
    public var seconds: [String: Double] = [:]
    public var custom: [Song] = []
    public var maps: [String: BeatMap] = [:]
    /// Apple Music track picked for each song.
    public var tracks: [String: Track] = [:]
    public var tempos: [String: Int] = [:]
    public var band = BandOptions()
    public var tunedOn: String?
    /// Last day each song was played to the end.
    public var playedOn: [String: String] = [:]
    public var onboarded = false

    public struct Track: Codable, Hashable, Identifiable, Sendable {
        public var id: String, title: String, artist: String, artwork: String?
        public init(id: String, title: String, artist: String, artwork: String?) { self.id = id; self.title = title; self.artist = artist; self.artwork = artwork }
    }

    public init() {}

    // Missing fields fall back to defaults, so an update never wipes saved practice.
    public init(from d: Decoder) throws {
        self.init()
        let c = try d.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ into: inout T) { if let v = try? c.decodeIfPresent(T.self, forKey: k) { into = v } }
        get(.known, &known); get(.scores, &scores); get(.plays, &plays); get(.seconds, &seconds); get(.custom, &custom)
        get(.maps, &maps); get(.tracks, &tracks); get(.tempos, &tempos); get(.band, &band); get(.onboarded, &onboarded); get(.playedOn, &playedOn)
        tunedOn = try? c.decodeIfPresent(String.self, forKey: .tunedOn)
    }

    // MARK: Days

    public static func day(_ d: Date, _ cal: Calendar = .current) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    public mutating func addPractice(_ s: Double, on d: Date = Date(), _ cal: Calendar = .current) {
        guard s > 0 else { return }
        seconds[Self.day(d, cal), default: 0] += s
    }
    /// Days in a row with at least a minute of practice. Today only counts once it's done, but never breaks the run.
    public func streak(today: Date = Date(), _ cal: Calendar = .current) -> Int {
        func did(_ d: Date) -> Bool { (seconds[Self.day(d, cal)] ?? 0) >= 60 }
        var d = today, n = 0
        if !did(d) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        while did(d) { n += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }
        return n
    }

    // MARK: Switch scores

    public static let target = 30, moveOn = 20
    public func best(_ p: ChordPair) -> Int? { scores.filter { $0.pair == p }.map(\.count).max() }
    public func history(_ p: ChordPair) -> [Score] { scores.filter { $0.pair == p }.sorted { $0.date < $1.date } }
    public var pairs: [ChordPair] {
        let k = knownInOrder
        return k.indices.flatMap { i in k.indices.filter { $0 > i }.map { ChordPair(k[i], k[$0]) } }
    }
    public var knownInOrder: [String] { ChordBook.all.map(\.name).filter(known.contains) }
    /// The pair that needs the most work: untested first, then the lowest best score.
    public var weakestPair: ChordPair? {
        pairs.min { (best($0) ?? -1, $0.id) < (best($1) ?? -1, $1.id) }
    }
    /// The next chord to learn, once every pair is comfortable.
    public var nextChord: Chord? {
        let ready = !pairs.isEmpty && pairs.allSatisfy { (best($0) ?? 0) >= Self.moveOn }
        return ready ? ChordBook.all.first { !known.contains($0.name) } : nil
    }

    // MARK: Songs

    public var songs: [Song] { custom + SongLibrary.all }
    public func missing(_ s: Song) -> [String] { s.chordNames.filter { !known.contains($0) } }
    public func canPlay(_ s: Song) -> Bool { missing(s).isEmpty }
    public func unlocks(_ chord: String) -> [Song] { SongLibrary.all.filter { missing($0) == [chord] } }

    /// A playable song that keeps the switching a bit under the player's best speed, least played first.
    public var suggestedSong: Song? {
        let open = SongLibrary.all.filter { $0.kind != .drill && canPlay($0) }
        func pace(_ s: Song) -> Double { Timeline(s).switchesPerMinute(bpm: s.bpm) }
        let limit = Double(pairs.compactMap(best).min() ?? 10) * 0.8
        let fits = open.filter { pace($0) <= max(6, limit) }
        return (fits.isEmpty ? open : fits).min {
            let a = (plays[$0.id] ?? 0, $0.kind == .popular ? 0 : 1, pace($0)), b = (plays[$1.id] ?? 0, $1.kind == .popular ? 0 : 1, pace($1))
            return a < b
        }
    }
}
