import Foundation

/// Links the clock of a recording to beats in the song.
public struct BeatMap: Codable, Hashable, Sendable {
    public struct Anchor: Codable, Hashable, Sendable { public var time: Double, beat: Double }
    public private(set) var anchors: [Anchor]
    public private(set) var secondsPerBeat: Double

    public init(time: Double, beat: Double = 0, secondsPerBeat: Double) {
        anchors = [Anchor(time: time, beat: beat)]; self.secondsPerBeat = secondsPerBeat
    }

    /// From a run of taps on the beat. One sloppy tap is thrown out.
    public init?(taps: [Double]) {
        guard taps.count >= 4, let first = taps.first else { return nil }
        var pts = taps.enumerated().map { (Double($0.offset), $0.element - first) }
        func fit() -> (a: Double, b: Double) {
            let n = Double(pts.count), mx = pts.reduce(0) { $0 + $1.0 } / n, my = pts.reduce(0) { $0 + $1.1 } / n
            let sxx = pts.reduce(0) { $0 + ($1.0 - mx) * ($1.0 - mx) }, sxy = pts.reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
            return (my - sxy / sxx * mx, sxy / sxx)
        }
        var f = fit()
        if pts.count >= 6, let w = pts.indices.max(by: { abs(pts[$0].1 - f.a - f.b * pts[$0].0) < abs(pts[$1].1 - f.a - f.b * pts[$1].0) }),
           abs(pts[w].1 - f.a - f.b * pts[w].0) > 0.06 { pts.remove(at: w); f = fit() }
        guard f.b > 0.2, f.b < 2.5 else { return nil }
        self.init(time: first + f.a, secondsPerBeat: f.b)
    }

    public var bpm: Double { 60 / secondsPerBeat }

    public func beat(at t: Double) -> Double {
        guard let i = anchors.lastIndex(where: { $0.time <= t }) else { return anchors[0].beat + (t - anchors[0].time) / secondsPerBeat }
        let a = anchors[i]
        if i + 1 < anchors.count {
            let b = anchors[i + 1]
            return a.beat + (t - a.time) * (b.beat - a.beat) / (b.time - a.time)
        }
        return a.beat + (t - a.time) / secondsPerBeat
    }

    public mutating func shift(beats: Double) { for i in anchors.indices { anchors[i].beat += beats } }
    /// Positive makes the chords come later.
    public mutating func shift(seconds: Double) { for i in anchors.indices { anchors[i].time += seconds } }

    /// Chords going by at half or double the right speed is the most common tapping mix-up.
    public mutating func scale(_ k: Double, at t: Double) {
        let b = beat(at: t)
        secondsPerBeat /= k
        anchors = [Anchor(time: t, beat: b.rounded())]
    }

    /// The player says a chord starts right now. Snaps there, and when it's far enough from the
    /// first point, uses the distance between them to correct the speed.
    public mutating func mark(songBeat: Int, length: Int, at t: Double) {
        let p = beat(at: t), L = Double(length)
        let target = ((p - Double(songBeat)) / L).rounded() * L + Double(songBeat)
        let off = target - p
        if let a = anchors.last, t - a.time > 15, abs(off) <= 1.5, target > a.beat {
            anchors.append(Anchor(time: t, beat: target))
            let f = anchors[0]
            secondsPerBeat = (t - f.time) / (target - f.beat)
        } else {
            anchors = [Anchor(time: t, beat: target)]
        }
    }
}

/// Turns a player's jumpy position reports into a steady clock.
public struct SmoothClock: Sendable {
    private var offset: Double?
    public init() {}
    /// Tell it what the player reported, and when.
    public mutating func report(position: Double, at now: Double) {
        let o = position - now
        guard let c = offset else { offset = o; return }
        offset = abs(o - c) > 0.3 ? o : c + (o - c) * 0.12
    }
    public func position(at now: Double) -> Double? { offset.map { $0 + now } }
    public mutating func reset() { offset = nil }
}
