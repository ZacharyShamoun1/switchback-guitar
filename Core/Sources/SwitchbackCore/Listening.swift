import Foundation

/// Plain radix-2 FFT. Small enough to read, fast enough for a phone.
public final class FFT {
    public let n: Int
    private let cosT: [Float], sinT: [Float], rev: [Int]
    public init(_ n: Int) {
        precondition(n > 1 && n & (n - 1) == 0, "size must be a power of two")
        self.n = n
        cosT = (0..<n / 2).map { Float(cos(2 * .pi * Double($0) / Double(n))) }
        sinT = (0..<n / 2).map { Float(sin(2 * .pi * Double($0) / Double(n))) }
        let bits = n.trailingZeroBitCount
        rev = (0..<n).map { i in (0..<bits).reduce(0) { $0 | ((i >> $1) & 1) << (bits - 1 - $1) } }
    }
    public func forward(_ re: inout [Float], _ im: inout [Float]) {
        for i in 0..<n where rev[i] > i { re.swapAt(i, rev[i]); im.swapAt(i, rev[i]) }
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { q in
            var size = 2
            while size <= n {
                let half = size / 2, step = n / size
                var s = 0
                while s < n {
                    for k in 0..<half {
                        let c = cosT[k * step], d = -sinT[k * step], a = s + k, b = a + half
                        let tr = r[b] * c - q[b] * d, ti = r[b] * d + q[b] * c
                        r[b] = r[a] - tr; q[b] = q[a] - ti
                        r[a] += tr; q[a] += ti
                    }
                    s += size
                }
                size *= 2
            }
        } }
    }
}

/// Works out which of a short list of chords is ringing, from the microphone.
public final class ChordListener {
    public struct Reading: Sendable {
        /// Best match, or nil when it's quiet or too close to call.
        public let chord: String?
        public let similarity: Float
        public let margin: Float
        public let level: Float
        public let time: Double
    }
    public let rate: Double
    public let window = 8192, hop = 2048
    private let fft: FFT, hann: [Float], lowBin: Int, highBin: Int
    private var ring: [Float] = [], fed = 0
    private var templates: [(name: String, v: [Float])] = []
    /// Quieter than this counts as silence.
    public var gate: Float = 0.0006
    /// How far the loudest peak must stand above the rest. Strings ring in sharp peaks, room noise doesn't.
    public var minRing: Float = 9
    public var minSimilarity: Float = 0.68
    public var minMargin: Float = 0.05

    public init(rate: Double, candidates: [String]) {
        self.rate = rate
        fft = FFT(8192)
        hann = (0..<8192).map { Float(0.5 - 0.5 * cos(2 * .pi * Double($0) / 8191)) }
        lowBin = max(2, Int(hertz(44.5) / rate * 8192))
        highBin = min(4094, Int(hertz(84.5) / rate * 8192))
        setCandidates(candidates)
    }

    public func setCandidates(_ names: [String]) {
        templates = names.compactMap { n in ChordBook.chord(n).map { (n, ChordListener.template($0)) } }
    }

    /// Expected pitch-class strengths for a shape, including the overtones each string adds.
    static func template(_ c: Chord) -> [Float] {
        var v = [Float](repeating: 0, count: 12)
        for m in c.midi {
            for h in 1...6 {
                let p = Double(m) + 12 * log2(Double(h))
                if p < 44.5 || p > 84.5 { continue }
                v[Int(p.rounded()) % 12] += Float(pow(0.62, Double(h - 1)))
            }
        }
        return unit(v.map { $0.squareRoot() })
    }
    static func unit(_ v: [Float]) -> [Float] {
        let s = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return s > 0 ? v.map { $0 / s } : v
    }

    public func reset() { ring.removeAll(keepingCapacity: true); fed = 0 }

    /// Feed microphone samples. Returns one reading per hop.
    public func feed(_ x: [Float]) -> [Reading] {
        ring += x
        var out: [Reading] = []
        while ring.count >= window {
            out.append(analyze(ring[0..<window], time: Double(fed + window) / rate))
            ring.removeFirst(hop); fed += hop
        }
        return out
    }

    func chroma(_ x: ArraySlice<Float>) -> (notes: [Float], ring: Float) {
        var re = [Float](repeating: 0, count: window), im = re, i = 0
        for s in x { re[i] = s * hann[i]; i += 1 }
        fft.forward(&re, &im)
        // Only true peaks count. Low strings are so close together that the edge of one note's
        // peak would otherwise look like its neighbor.
        var mag = [Float](repeating: 0, count: highBin + 3)
        var top: Float = 0
        for k in (lowBin - 2)...(highBin + 2) { mag[k] = (re[k] * re[k] + im[k] * im[k]).squareRoot(); top = max(top, mag[k]) }
        var best = [Float](repeating: 0, count: 128)
        for k in lowBin...highBin where mag[k] > mag[k - 1] && mag[k] >= mag[k + 1] && mag[k] > top * 0.012 {
            let a = log(mag[k - 1] + 1e-9), b = log(mag[k] + 1e-9), d = log(mag[k + 1] + 1e-9), q = a - 2 * b + d
            let f = (Double(k) + (q != 0 ? Double(0.5 * (a - d) / q) : 0)) * rate / Double(window)
            let m = 69 + 12 * log2(f / 440), n = Int(m.rounded())
            guard n >= 0, n < 128, abs(m - Double(n)) < 0.4 else { continue }
            best[n] = max(best[n], mag[k])
        }
        var c = [Float](repeating: 0, count: 12)
        for n in 0..<128 where best[n] > 0 { c[n % 12] += best[n] }
        let mean = mag.reduce(0, +) / Float(highBin - lowBin + 5)
        return (c, mean > 0 ? top / mean : 0)
    }

    private func analyze(_ x: ArraySlice<Float>, time: Double) -> Reading {
        // Level comes from the newest part, so an old strum doesn't hide a new one.
        let level = (x.suffix(hop * 2).reduce(0) { $0 + $1 * $1 } / Float(hop * 2)).squareRoot()
        guard level > gate, !templates.isEmpty else { return Reading(chord: nil, similarity: 0, margin: 0, level: level, time: time) }
        let heard = chroma(x)
        guard heard.ring >= minRing else { return Reading(chord: nil, similarity: 0, margin: 0, level: level, time: time) }
        let v = ChordListener.unit(heard.notes.map { $0.squareRoot() })
        var best = -Float.infinity, win = 0
        for (i, t) in templates.enumerated() {
            let s = zip(v, t.v).reduce(0) { $0 + $1.0 * $1.1 }
            if s > best { best = s; win = i }
        }
        // How far the sound leans toward the winner, measured along the line between two shapes.
        // Chords that share most of their notes get judged on the notes that differ.
        var margin: Float = 1
        let w = templates[win].v
        for (i, t) in templates.enumerated() where i != win {
            var lean: Float = 0, size: Float = 0
            for k in 0..<12 { let d = w[k] - t.v[k]; lean += v[k] * d; size += d * d }
            margin = min(margin, size > 0 ? lean / size.squareRoot() : 0)
        }
        let sure = best >= minSimilarity && margin >= minMargin
        return Reading(chord: sure ? templates[win].name : nil, similarity: best, margin: margin, level: level, time: time)
    }
}

/// Counts chord switches from readings. Needs two matching readings in a row before it believes a chord.
public struct SwitchCounter: Sendable {
    public private(set) var count = 0
    public private(set) var current: String?
    public private(set) var times: [Double] = []
    private var pending: String?, streak = 0
    public var needed = 3
    public var minGap = 0.3
    public init() {}

    /// Returns true when this reading completes a switch.
    @discardableResult
    public mutating func add(_ r: ChordListener.Reading) -> Bool {
        guard let c = r.chord else { return false }
        if c == pending { streak += 1 } else { pending = c; streak = 1 }
        guard streak >= needed, c != current else { return false }
        if let last = times.last, r.time - last < minGap { return false }
        let first = current == nil
        current = c
        if first { return false }
        count += 1; times.append(r.time)
        return true
    }
    public var slowestGap: Double? { zip(times.dropFirst(), times).map { $0 - $1 }.max() }
}

/// Finds the pitch of a single string.
public final class PitchFinder {
    public struct Pitch: Sendable { public let frequency: Double, clarity: Double }
    public let rate: Double, window: Int
    private let fft: FFT
    public init(rate: Double, window: Int = 4096) { self.rate = rate; self.window = window; fft = FFT(window * 2) }

    /// McLeod pitch method: the first strong peak of a normalized autocorrelation.
    public func find(_ x: [Float]) -> Pitch? {
        guard x.count >= window else { return nil }
        let s = Array(x.suffix(window)), mean = s.reduce(0, +) / Float(window)
        var re = [Float](repeating: 0, count: window * 2), im = re
        var energy: Float = 0
        for i in 0..<window { re[i] = s[i] - mean; energy += re[i] * re[i] }
        guard (energy / Float(window)).squareRoot() > 0.0015 else { return nil }
        let y = re
        fft.forward(&re, &im)
        for i in 0..<re.count { re[i] = re[i] * re[i] + im[i] * im[i]; im[i] = 0 }
        fft.forward(&re, &im)
        let k = 1 / Float(re.count), maxLag = min(window / 2, Int(rate / 62)), minLag = max(2, Int(rate / 700))
        var m = 2 * energy, n = [Float](repeating: 0, count: maxLag + 2)
        for t in 0..<(maxLag + 2) {
            if t > 0 { m -= y[t - 1] * y[t - 1] + y[window - t] * y[window - t] }
            n[t] = m > 0 ? 2 * re[t] * k / m : 0
        }
        var peaks: [(Int, Float)] = [], t = 1
        while t <= maxLag, n[t] > 0 { t += 1 }
        while t <= maxLag {
            while t <= maxLag, n[t] <= 0 { t += 1 }
            var bi = -1, bv: Float = 0
            while t <= maxLag, n[t] > 0 { if n[t] > bv, n[t] >= n[t - 1], n[t] >= n[t + 1] { bv = n[t]; bi = t }; t += 1 }
            if bi >= minLag { peaks.append((bi, bv)) }
        }
        guard let top = peaks.map(\.1).max(), top > 0.6, let p = peaks.first(where: { $0.1 >= 0.9 * top }) else { return nil }
        let a = Double(n[p.0 - 1]), b = Double(n[p.0]), c = Double(n[p.0 + 1]), d = a - 2 * b + c
        let shift = d != 0 ? 0.5 * (a - c) / d : 0
        return Pitch(frequency: rate / (Double(p.0) + shift), clarity: min(1, b - 0.25 * (a - c) * shift))
    }
}

public enum Tuning {
    public struct Reading: Hashable, Sendable {
        public let string: Int
        public let cents: Double
        public var inTune: Bool { abs(cents) <= 5 }
    }
    public static func cents(_ f: Double, to midi: Int) -> Double { 1200 * log2(f / hertz(Double(midi))) }

    /// Nearest string, or the one the player picked. A picked string is needed when it's far out of tune.
    public static func read(_ f: Double, string: Int? = nil) -> Reading {
        if let s = string { return Reading(string: s, cents: cents(f, to: Chord.openStrings[s])) }
        let s = (0..<6).min { abs(cents(f, to: Chord.openStrings[$0])) < abs(cents(f, to: Chord.openStrings[$1])) }!
        return Reading(string: s, cents: cents(f, to: Chord.openStrings[s]))
    }
    public static func advice(_ r: Reading) -> String {
        if r.inTune { return "In tune" }
        if r.cents > 250 { return "Way too high. Loosen it so it doesn't snap." }
        if r.cents > 0 { return r.cents > 50 ? "Too high. Loosen it." : "A bit high. Loosen slightly." }
        return r.cents < -50 ? "Too low. Tighten slowly." : "A bit low. Tighten slightly."
    }
}
