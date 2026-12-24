import XCTest

final class ScreensTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor private func launch(_ args: [String]) -> XCUIApplication {
        let a = XCUIApplication(); a.launchArguments = ["-demo"] + args; a.launch(); return a
    }
    @MainActor private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.8)
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.name = name; s.lifetime = .keepAlways; add(s)
    }

    @MainActor func testScreens() {
        var a = launch([]); XCTAssert(a.staticTexts["days in a row"].exists || a.buttons.count > 3); shot("01-today")
        a.tabBars.buttons["Songs"].tap(); shot("02-songs")
        a.buttons["All"].tap(); a.swipeUp(); shot("03-songs-all")
        a.tabBars.buttons["Switches"].tap(); shot("04-switches")
        a.tabBars.buttons["Tools"].tap(); shot("05-tools")
        a = launch(["-song", "usa"]); shot("06-player-idle")
        a.swipeUp(); shot("07-player-options")
        a = launch(["-song", "skip", "-demoBeat", "6.3"]); shot("08-player-moving")
        a = launch(["-song", "heaven", "-demoBeat", "20.6"]); shot("09-player-chords")
        a = launch(["-song", "dusty"]); a.buttons["Real song"].tap(); shot("10-real-song")
        a = launch(["-tool", "metronome"]); shot("11-metronome")
        a = launch(["-tool", "chords"]); shot("12-chords")
        a = launch(["-tool", "E"]); shot("13-chord-e")
    }

    @MainActor func testPlayStopAndCount() {
        let a = launch(["-song", "usa"])
        let play = a.buttons["Play"]; XCTAssert(play.waitForExistence(timeout: 5)); play.tap()
        XCTAssert(a.buttons["Stop"].waitForExistence(timeout: 15), "Playback never started")
        Thread.sleep(forTimeInterval: 8); shot("20-playing")
        a.buttons["Stop"].tap(); XCTAssert(a.buttons["Play"].waitForExistence(timeout: 5))
    }

    @MainActor func testMetronomeAndSongEditor() {
        var a = launch(["-tool", "metronome"])
        a.buttons["Start"].tap(); Thread.sleep(forTimeInterval: 2); shot("21-metronome-on"); a.buttons["Stop"].tap()
        a = launch(["-tab", "songs"])
        a.buttons["Folk"].tap()
        let add = a.buttons["Add your own song"]
        for _ in 0..<8 where !add.isHittable { a.swipeUp() }
        add.tap()
        a.textFields["Song name"].tap(); a.textFields["Song name"].typeText("Test tune"); shot("22-editor")
        a.buttons["Save"].tap()
        a.swipeDown(velocity: .fast); a.swipeDown(velocity: .fast); a.buttons["Popular"].tap()
        XCTAssert(a.staticTexts["Test tune"].waitForExistence(timeout: 5)); shot("23-added")
    }

    @MainActor func testLiningUpWithAnotherApp() throws {
        let a = launch(["-song", "usa"])
        a.buttons["Real song"].tap(); a.buttons["Another app"].tap(); a.buttons["I'm ready to tap"].tap()
        let pad = a.buttons["Tap on every beat"]; XCTAssert(pad.waitForExistence(timeout: 5))
        let spot = a.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: pad.frame.midX, dy: pad.frame.midY))
        let began = Date()
        for _ in 0..<8 { spot.tap() }
        // A slow build machine can't tap in rhythm, and the app is right to start over when taps are seconds apart.
        try XCTSkipIf(Date().timeIntervalSince(began) > 12, "This Mac is too slow to tap a beat")
        XCTAssert(a.buttons["Next chord"].waitForExistence(timeout: 5), "Eight taps should start the chords"); shot("14-lining-up")
        a.buttons["Next chord"].tap(); a.buttons["1 beat sooner"].tap(); a.buttons["Press when A starts"].tap(); shot("15-lined-up")
        a.buttons["Stop"].tap()
    }

    @MainActor func testCountingByHand() {
        let a = launch(["-tab", "switches"])
        a.switches.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        a.buttons["Start the minute"].tap(); Thread.sleep(forTimeInterval: 1.2); shot("16-countdown")
        XCTAssert(a.buttons["Stop"].waitForExistence(timeout: 8)); Thread.sleep(forTimeInterval: 2); shot("17-counting")
        XCTAssert(a.buttons["Save"].waitForExistence(timeout: 75)); shot("18-result")
        a.buttons["Save"].tap(); XCTAssert(a.buttons["Start the minute"].waitForExistence(timeout: 5))
    }

    @MainActor func testDark() {
        _ = launch(["-dark"]); shot("30-dark-today")
        _ = launch(["-dark", "-song", "skip", "-demoBeat", "6.3"]); shot("31-dark-player")
        _ = launch(["-dark", "-tab", "switches"]); shot("32-dark-switches")
        _ = launch(["-dark", "-tool", "metronome"]); shot("33-dark-metronome")
    }

    /// Turning down the microphone should explain itself, not crash or hang.
    @MainActor func testWaitModeWithoutMicrophone() {
        addUIInterruptionMonitor(withDescription: "mic") { alert in
            for b in alert.buttons.allElementsBoundByIndex where b.label.hasPrefix("Don") { b.tap(); return true }
            return false
        }
        let a = launch(["-song", "usa"])
        a.buttons["Wait for me"].tap(); a.buttons["Start"].tap()
        Thread.sleep(forTimeInterval: 1.5)
        let spring = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let no = spring.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        if no.waitForExistence(timeout: 4) { no.tap() }
        shot("26-no-mic")
        XCTAssert(a.buttons["Open Settings"].waitForExistence(timeout: 6) || a.buttons["Stop"].exists)
    }

    @MainActor func testWelcome() {
        let a = XCUIApplication(); a.launchArguments = []; a.launch()
        XCTAssert(a.buttons["Start playing"].waitForExistence(timeout: 5)); shot("24-welcome")
        a.buttons["Start playing"].tap(); shot("25-first-day")
    }
}
