import Foundation
import Observation
import SwitchbackCore

/// Holds everything that gets saved, and writes it to disk when it changes.
@MainActor @Observable
final class Store {
    var log: PracticeLog { didSet { if log != oldValue { scheduleSave() } } }
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private let url: URL?

    init() {
        let dir = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appending(path: "practice.json")
        #if DEBUG
        if let demo = Demo.log { log = demo; url = nil; return }
        #endif
        url = file
        if let d = try? Data(contentsOf: file) {
            if let l = try? JSONDecoder().decode(PracticeLog.self, from: d) { log = l }
            else {
                // Never overwrite a file that can't be read. Set it aside instead.
                try? FileManager.default.moveItem(at: file, to: dir.appending(path: "practice-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
                log = PracticeLog()
            }
        } else { log = PracticeLog() }
    }

    private func scheduleSave() {
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.saveNow() }
        }
    }
    func saveNow() {
        guard let url, let d = try? JSONEncoder().encode(log) else { return }
        try? d.write(to: url, options: .atomic)
    }

    var today: String { PracticeLog.day(Date()) }

    func song(_ id: String) -> Song? { log.custom.first { $0.id == id } ?? SongLibrary.song(id) }

    func finished(_ song: Song) {
        log.plays[song.id, default: 0] += 1
        log.playedOn[song.id] = today
    }
    func practiced(since start: Date?) {
        guard let start else { return }
        // Anything over two hours is a phone left running, not practice.
        log.addPractice(min(7200, Date().timeIntervalSince(start)))
    }
}

#if DEBUG
/// Fixed data for screenshots and interface tests.
enum Demo {
    static let on = ProcessInfo.processInfo.arguments.contains("-demo")
    /// Freezes the song player at a beat, with no sound.
    static let beat: Double? = UserDefaults.standard.object(forKey: "demoBeat") as? Double ?? (UserDefaults.standard.string(forKey: "demoBeat").flatMap(Double.init))
    static var log: PracticeLog? {
        guard on else { return nil }
        var l = PracticeLog()
        l.onboarded = true
        let cal = Calendar.current, now = Date()
        for (ago, n) in [(6, 11), (5, 12), (4, 15), (3, 17), (2, 20), (1, 23)] {
            let d = cal.date(byAdding: .day, value: -ago, to: now)!
            l.scores.append(Score(date: d, pair: ChordPair("A", "D"), count: n, heardByMic: true))
            l.addPractice(Double(900 + ago * 60), on: d)
        }
        return l
    }
}
#endif
