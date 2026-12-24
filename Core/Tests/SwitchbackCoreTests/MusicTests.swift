import XCTest
@testable import SwitchbackCore

final class MusicTests: XCTestCase {
    let rate = 44_100.0

    func testTimelineWrapsAround() {
        let t = Timeline(SongLibrary.song("dance")!)
        XCTAssertEqual(t.length, 8); XCTAssertEqual(t.switches, 2)
        XCTAssertEqual(t.beat(0).chord, "D"); XCTAssertEqual(t.beat(4).sinceSwitch, 0); XCTAssertEqual(t.beat(7).next, "D")
        XCTAssertEqual(t.beat(-1).chord, "A"); XCTAssertEqual(t.beat(8), t.beat(0))
        XCTAssertEqual(t.switchesPerMinute(bpm: 60), 15, accuracy: 0.001)
    }
    func testOneChordSongDoesNotHang() {
        let t = Timeline(Song(id: "x", title: "x", kind: .custom, bpm: 60, bars: [Bar(chords: ["A"])]))
        XCTAssertEqual(t.switches, 0); XCTAssertFalse(t.isMoving(t.beat(3), lead: 2)); XCTAssertTrue(t.isMoving(t.beat(3), lead: 2) == false)
    }
    /// The melody's strong beats should agree with the chord underneath nearly everywhere.
    func testTunesFitTheirChords() {
        for s in SongLibrary.folk where s.hasMelody {
            let t = Timeline(s)
            let strong = t.melody.filter { $0.start >= 0 && $0.start.truncatingRemainder(dividingBy: Double(s.beatsPerBar)) == 0 }
            let fits = strong.filter { ChordBook.chord(t.beat(Int($0.start)).chord)!.tones.contains($0.midi % 12) }.count
            XCTAssertGreaterThanOrEqual(Double(fits), Double(strong.count) * 0.7, "\(s.title): \(fits) of \(strong.count)")
        }
    }
    func testRenderedSongIsTheRightLengthAndNeverClips() {
        let synth = Synth(rate: rate)
        for s in SongLibrary.all.prefix(20) {
            let r = SongRenderer.render(s, bpm: 97, options: BandOptions(), synth: synth), n = Timeline(s).length
            XCTAssertEqual(Double(r.loop.count), Double(n) * r.framesPerBeat, accuracy: 1)
            XCTAssertEqual(Double(r.intro.count), Double(n + 2 * s.beatsPerBar) * r.framesPerBeat, accuracy: 2)
            XCTAssertLessThan(r.loop.map(abs).max()!, 1); XCTAssertLessThan(r.intro.map(abs).max()!, 1)
            XCTAssertEqual(r.beat(atFrame: Double(2 * s.beatsPerBar) * r.framesPerBeat), 0, accuracy: 0.001)
        }
    }
    /// A tuner needs its own reference notes to be right.
    func testSynthStringsAreInTune() {
        let synth = Synth(rate: rate), f = PitchFinder(rate: rate)
        for m in Chord.openStrings + [57, 61, 62, 66, 67] {
            let x = Array(synth.pluck(m)[12_000..<(12_000 + 4096)])
            let p = f.find(x)
            XCTAssertNotNil(p)
            XCTAssertEqual(Tuning.cents(p!.frequency, to: m), 0, accuracy: 4, "note \(m)")
        }
    }
    func testTunerPicksStringsAndGivesSafeAdvice() {
        XCTAssertEqual(Tuning.read(110).string, 1); XCTAssertTrue(Tuning.read(110.1).inTune)
        // A thin E string slack enough to read as C, the case that confuses automatic tuners.
        XCTAssertEqual(Tuning.read(261.6).string, 4)
        let r = Tuning.read(261.6, string: 5)
        XCTAssertEqual(r.string, 5); XCTAssertTrue(Tuning.advice(r).contains("Tighten"))
        XCTAssertTrue(Tuning.advice(Tuning.read(440, string: 5)).contains("snap"))
    }

    // MARK: Listening, on synthesized strums

    func strums(_ names: [String], every: Double) -> [Float] {
        let synth = Synth(rate: rate)
        var out = [Float](repeating: 0, count: Int((Double(names.count) * every + 1) * rate))
        for (i, n) in names.enumerated() {
            let x = SongRenderer.strum(ChordBook.chord(n)!, synth: synth, gap: 0.012), at = Int((0.3 + Double(i) * every) * rate), stop = Int((every - 0.12) * rate)
            for j in 0..<min(x.count, stop + 2000) where at + j < out.count { out[at + j] += x[j] * 0.3 * (j > stop ? Float(max(0, 2000 - (j - stop))) / 2000 : 1) }
        }
        return out
    }
    func testCountsSwitches() {
        for (a, b) in [("A", "D"), ("D", "E"), ("A", "E"), ("Am", "Fmaj7"), ("C", "G"), ("Em", "G")] {
            let l = ChordListener(rate: rate, candidates: [a, b])
            var c = SwitchCounter()
            for r in l.feed(strums((0..<21).map { $0 % 2 == 0 ? a : b }, every: 1.2)) { c.add(r) }
            XCTAssertEqual(c.count, 20, "\(a) \(b)")
        }
    }
    func testIgnoresRepeatsSilenceAndNoise() {
        var c = SwitchCounter()
        let l = ChordListener(rate: rate, candidates: ["A", "D"])
        for r in l.feed(strums(Array(repeating: "A", count: 12), every: 1)) { c.add(r) }
        XCTAssertEqual(c.count, 0)
        var z = Noise(4)
        for r in l.feed((0..<Int(rate * 20)).map { _ in z.next() * 0.02 }) { c.add(r) }
        XCTAssertEqual(c.count, 0)
    }
    func testScoring() {
        let t = Timeline(SongLibrary.song("dance")!)
        var g = SongGrader(t)
        func r(_ c: String?, _ time: Double) -> ChordListener.Reading { .init(chord: c, similarity: 1, margin: 1, level: 0.1, time: time) }
        // 60 bpm. First D right away, first A 2 seconds late, second D never, then one more bar to close it out.
        for i in 0..<140 {
            let b = Double(i) * 0.1
            let c = b < 6 ? "D" : "A"
            g.add(r(c, b), beat: b, secondsPerBeat: 1)
        }
        XCTAssertEqual(g.marks.map(\.result), [.onTime, .late, .missed, .onTime])
    }
    func testWaitMode() {
        var w = WaitMode(Timeline(SongLibrary.song("dance")!))
        func r(_ c: String?) -> ChordListener.Reading { .init(chord: c, similarity: 1, margin: 1, level: 0.1, time: 0) }
        XCTAssertEqual(w.chord, "D"); w.add(r("A")); w.add(r("A")); XCTAssertEqual(w.hits, 0)
        w.add(r("D")); w.add(r(nil)); w.add(r("D")); XCTAssertEqual(w.hits, 1); XCTAssertEqual(w.chord, "A")
    }

    // MARK: Lining up with recordings

    func testTapsBecomeAMap() {
        let sloppy = [0.01, -0.02, 0.015, 0, 0.02, -0.01, 0.005, -0.015]
        let m = BeatMap(taps: sloppy.enumerated().map { 10 + Double($0.offset) * 0.5 + $0.element })!
        XCTAssertEqual(m.bpm, 120, accuracy: 2); XCTAssertEqual(m.beat(at: 12), 4, accuracy: 0.05)
        var bad = (0..<8).map { 10 + Double($0) * 0.5 }; bad[4] += 0.2
        XCTAssertEqual(BeatMap(taps: bad)!.bpm, 120, accuracy: 0.5)
        XCTAssertNil(BeatMap(taps: [1, 1, 1, 1]))
    }
    func testMarkingTheStartFixesPositionThenSpeed() {
        // True song: 0.5 s per beat, pattern of 32 beats starting at 5 s. The tapped speed is 1% off.
        var m = BeatMap(time: 5.5, secondsPerBeat: 0.505)
        m.mark(songBeat: 0, length: 32, at: 5)
        XCTAssertEqual(m.beat(at: 5), 0, accuracy: 0.001)
        m.mark(songBeat: 0, length: 32, at: 5 + 64 * 0.5)
        XCTAssertEqual(m.secondsPerBeat, 0.5, accuracy: 0.0001)
        XCTAssertEqual(m.beat(at: 5 + 200 * 0.5), 200, accuracy: 0.05); XCTAssertEqual(m.beat(at: 5 + 32 * 0.5), 32, accuracy: 0.05)
    }
    func testDoubleSpeed() {
        var m = BeatMap(time: 0, secondsPerBeat: 1); m.scale(2, at: 10)
        XCTAssertEqual(m.beat(at: 11) - m.beat(at: 10), 2, accuracy: 0.001)
    }
    func testClockSmoothsJitterButFollowsJumps() {
        var c = SmoothClock()
        for i in 0..<50 { c.report(position: Double(i) * 0.2 + (i % 2 == 0 ? 0.03 : -0.03), at: 100 + Double(i) * 0.2) }
        XCTAssertEqual(c.position(at: 110)!, 10, accuracy: 0.02)
        c.report(position: 60, at: 111); XCTAssertEqual(c.position(at: 111)!, 60, accuracy: 0.001)
    }

    // MARK: Progress

    func testStreak() {
        var l = PracticeLog(); let cal = Calendar(identifier: .gregorian), now = Date()
        for d in 1...3 { l.addPractice(120, on: cal.date(byAdding: .day, value: -d, to: now)!, cal) }
        XCTAssertEqual(l.streak(today: now, cal), 3)
        l.addPractice(30, on: now, cal); XCTAssertEqual(l.streak(today: now, cal), 3)
        l.addPractice(40, on: now, cal); XCTAssertEqual(l.streak(today: now, cal), 4)
        l.seconds.removeValue(forKey: PracticeLog.day(cal.date(byAdding: .day, value: -2, to: now)!, cal)); XCTAssertEqual(l.streak(today: now, cal), 2)
    }
    func testNextChordComesAtTwenty() {
        var l = PracticeLog(); XCTAssertNil(l.nextChord)
        l.scores.append(Score(date: Date(), pair: ChordPair("D", "A"), count: 19, heardByMic: true)); XCTAssertNil(l.nextChord)
        l.scores.append(Score(date: Date(), pair: ChordPair("A", "D"), count: 23, heardByMic: true)); XCTAssertEqual(l.nextChord?.name, "E")
        XCTAssertTrue(l.unlocks("E").contains { $0.id == "birds" })
        l.known.append("E"); XCTAssertNil(l.nextChord); XCTAssertNotEqual(l.weakestPair, ChordPair("A", "D"))
        XCTAssertNotNil(l.suggestedSong); XCTAssertTrue(l.canPlay(l.suggestedSong!))
    }
    func testSavedFilesSurviveUpdates() throws {
        var l = PracticeLog(); l.known.append("E"); l.custom = [SongLibrary.song("usa")!]; l.maps["usa"] = BeatMap(time: 1, secondsPerBeat: 0.5)
        l.scores.append(Score(date: Date(timeIntervalSince1970: 1000), pair: ChordPair("A", "D"), count: 23, heardByMic: false))
        XCTAssertEqual(try JSONDecoder().decode(PracticeLog.self, from: JSONEncoder().encode(l)), l)
        // An older or odd file keeps whatever it can.
        let old = try JSONDecoder().decode(PracticeLog.self, from: Data(#"{"known":["A","D","G"],"seconds":"broken","future":1}"#.utf8))
        XCTAssertEqual(old.known, ["A", "D", "G"]); XCTAssertEqual(old.seconds, [:])
    }
}
