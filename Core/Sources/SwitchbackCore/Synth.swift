import Foundation

@inline(__always) public func hertz(_ midi: Double) -> Double { 440 * pow(2, (midi - 69) / 12) }

/// Small deterministic random source, so the same song always sounds the same.
struct Noise {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> Float {
        s ^= s << 13; s ^= s >> 7; s ^= s << 17
        return Float(Int64(bitPattern: s) >> 40) / Float(1 << 23)
    }
}

/// Builds every sound in the app from scratch: plucked strings, drums, bass, clicks.
public final class Synth {
    public let rate: Double
    private var plucks: [Int: [Float]] = [:]
    private var basses: [Int: [Float]] = [:]
    public init(rate: Double) { self.rate = rate }

    /// Plucked steel string (Karplus-Strong with tuning correction, pick position and a soft body).
    public func pluck(_ midi: Int) -> [Float] {
        if let p = plucks[midi] { return p }
        let f = hertz(Double(midi)), n = Int(rate * 3.2)
        // The two-point average delays by half a sample. An allpass makes up the fraction.
        let period = rate / f - 0.5
        var whole = Int(period), frac = period - Double(Int(period))
        if frac < 0.1 { whole -= 1; frac += 1 }
        let ap = Float((1 - frac) / (1 + frac))
        var noise = Noise(UInt64(midi + 7))
        var line = [Float](repeating: 0, count: whole)
        var lp: Float = 0
        for i in 0..<whole { lp = 0.45 * lp + 0.55 * noise.next(); line[i] = lp }
        // Picking about a sixth of the way along the string thins out every sixth harmonic.
        let pick = max(1, whole / 6), src = line
        for i in 0..<whole { line[i] = src[i] - 0.8 * src[(i + whole - pick) % whole] }
        let mean = line.reduce(0, +) / Float(whole)
        for i in 0..<whole { line[i] -= mean }
        let decay = Float(pow(0.001, 1 / (f * (midi < 52 ? 5.5 : 4.0))))
        var out = [Float](repeating: 0, count: n), idx = 0, last: Float = 0, apX: Float = 0, apY: Float = 0
        for i in 0..<n {
            let x = line[idx]
            out[i] = x
            let avg = decay * 0.5 * (x + last)
            last = x
            let y = ap * avg + apX - ap * apY
            apX = avg; apY = y
            line[idx] = y
            idx += 1; if idx == whole { idx = 0 }
        }
        // Body: a gentle low resonance around 110 Hz plus the direct string.
        let w = 2 * Double.pi * 110 / rate, r = 0.992
        let b1 = Float(2 * r * cos(w)), b2 = Float(-r * r), g = Float((1 - r) * 0.9)
        var y1: Float = 0, y2: Float = 0, peak: Float = 0
        let fade = Int(rate * 0.4), attack = Int(rate * 0.0015)
        for i in 0..<n {
            let y = g * out[i] + b1 * y1 + b2 * y2
            y2 = y1; y1 = y
            var v = out[i] + 1.4 * y
            if i > n - fade { v *= Float(n - i) / Float(fade) }
            if i < attack { v *= Float(i) / Float(attack) }
            out[i] = v; peak = max(peak, abs(v))
        }
        if peak > 0 { let k = 0.5 / peak; for i in 0..<n { out[i] *= k } }
        plucks[midi] = out
        return out
    }

    public func bass(_ midi: Int, seconds: Double) -> [Float] {
        let key = midi * 100_000 + Int(seconds * 1000)
        if let b = basses[key] { return b }
        let n = max(1, Int(seconds * rate)), f = hertz(Double(midi))
        var out = [Float](repeating: 0, count: n)
        let rel = Double(min(n, Int(rate * 0.05)))
        for h in 1...7 {
            let amp = 0.42 / pow(Double(h), 1.25), step = 2 * Double.pi * f * Double(h) / rate
            for i in 0..<n { out[i] += Float(amp * exp(-Double(i) / rate * (0.9 + Double(h) * 1.6)) * sin(step * Double(i))) }
        }
        for i in 0..<n { out[i] *= Float(min(1, Double(i) / (rate * 0.006)) * min(1, Double(n - i) / rel)) }
        basses[key] = out
        return out
    }

    public private(set) lazy var kick: [Float] = {
        let n = Int(rate * 0.3); var ph = 0.0
        return (0..<n).map { i in
            let t = Double(i) / rate
            ph += 2 * .pi * (48 + 130 * exp(-t * 38)) / rate
            return Float(sin(ph) * exp(-t * 13) * 0.85 * min(1, Double(n - i) / 400))
        }
    }()
    private func burst(_ seconds: Double, _ decay: Double, _ gain: Float, high: Float, seed: UInt64) -> [Float] {
        let n = Int(rate * seconds); var z = Noise(seed), lp: Float = 0
        return (0..<n).map { i in
            let x = z.next(); lp += high * (x - lp)
            return (x - lp) * gain * Float(exp(-Double(i) / rate * decay))
        }
    }
    public private(set) lazy var snare: [Float] = {
        var o = burst(0.22, 24, 0.36, high: 0.18, seed: 3)
        for i in 0..<o.count { let t = Double(i) / rate; o[i] += Float(sin(2 * .pi * 190 * t) * exp(-t * 34) * 0.32) }
        return o
    }()
    public private(set) lazy var hat: [Float] = burst(0.07, 75, 0.17, high: 0.75, seed: 5)
    public private(set) lazy var crash: [Float] = burst(1.2, 4.2, 0.15, high: 0.6, seed: 9)

    public func blip(_ freq: Double, _ seconds: Double, _ gain: Double) -> [Float] {
        let n = Int(rate * seconds)
        return (0..<n).map { i in
            let t = Double(i) / rate
            return Float(sin(2 * .pi * freq * t) * gain * min(1, t / 0.0015) * exp(-t * 5 / seconds) * min(1, Double(n - i) / 60))
        }
    }
    /// A soft flute-like lead for the tune.
    public func lead(_ midi: Int, seconds: Double) -> [Float] {
        let n = max(1, Int(seconds * rate)), f = hertz(Double(midi))
        return (0..<n).map { i in
            let t = Double(i) / rate, p = 2 * Double.pi * f * t
            let env = min(1, t / 0.02) * min(1, Double(n - i) / (rate * 0.06)) * (0.65 + 0.35 * exp(-t * 3))
            return Float((sin(p) + 0.28 * sin(2 * p) + 0.1 * sin(3 * p)) * 0.24 * env)
        }
    }
}
