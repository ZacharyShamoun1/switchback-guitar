import XCTest
@testable import SwitchbackCore

final class BasicsTests: XCTestCase {
    func testEveryShapeOnlyPlaysNotesInItsChord() {
        for c in ChordBook.all {
            XCTAssertEqual(c.frets.count, 6, c.name)
            XCTAssertEqual(c.fingers.count, 6, c.name)
            XCTAssertEqual(Set(c.midi.map { $0 % 12 }), Set(c.tones), c.name)
            for s in 0..<6 { XCTAssertEqual((c.frets[s] ?? 0) > 0, c.fingers[s] != nil, "\(c.name) string \(s)") }
        }
    }
    func testMelodyFillsEveryBar() {
        for s in SongLibrary.all {
            for (i, b) in s.bars.enumerated() where !b.melody.isEmpty {
                XCTAssertEqual(Melody.parse(b.melody, at: 0).end, Double(s.beatsPerBar), accuracy: 0.001, "\(s.title) bar \(i + 1)")
            }
            for c in s.chordNames { XCTAssertNotNil(ChordBook.chord(c), "\(s.title) uses \(c)") }
        }
    }
    func testSwitchDirections() {
        let a = ChordBook.chord("A")!, d = ChordBook.chord("D")!, e = ChordBook.chord("E")!, am = ChordBook.chord("Am")!
        XCTAssertEqual(SwitchGuide.steps(from: a, to: d), ["Index stays down.", "Ring slides up one fret.", "Middle moves to the thinnest string, fret 2."])
        XCTAssertEqual(SwitchGuide.steps(from: e, to: am), ["Keep the shape. Move all your fingers one string thinner."])
    }
}
