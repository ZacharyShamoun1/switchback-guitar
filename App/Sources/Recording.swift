import Foundation
import MediaPlayer
import SwitchbackCore

/// Finds songs with Apple's public search. Nothing about you is sent, only the search words.
enum MusicSearch {
    private struct Reply: Decodable {
        struct Item: Decodable { let trackId: Int?, trackName: String?, artistName: String?, artworkUrl100: String? }
        let results: [Item]
    }
    static func find(_ words: String) async throws -> [PracticeLog.Track] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: words), .init(name: "entity", value: "song"), .init(name: "limit", value: "12"),
                        .init(name: "country", value: Locale.current.region?.identifier ?? "US")]
        let (d, _) = try await URLSession.shared.data(from: c.url!)
        return try JSONDecoder().decode(Reply.self, from: d).results.compactMap { r in
            guard let id = r.trackId, let t = r.trackName else { return nil }
            return .init(id: String(id), title: t, artist: r.artistName ?? "", artwork: r.artworkUrl100)
        }
    }
}

/// Plays a track from Apple Music and reports where it is.
@MainActor
final class RecordingPlayer {
    enum Problem: LocalizedError {
        case denied, cannotPlay
        var errorDescription: String? {
            switch self {
            case .denied: "Switchback isn't allowed to use Apple Music. Turn it on in Settings, under Apps, then Switchback."
            case .cannotPlay: "Apple Music couldn't play this song. That needs an Apple Music subscription and a connection. You can also play it from another app and tap along."
            }
        }
    }
    private lazy var player = MPMusicPlayerController.applicationMusicPlayer
    private var clock = SmoothClock()
    private var poll: Timer?
    private(set) var playing = false
    private var began = false
    var onEnd: (() -> Void)?

    static var now: Double { ProcessInfo.processInfo.systemUptime }

    func play(_ track: PracticeLog.Track) async throws {
        stop()
        guard await MPMediaLibrary.requestAuthorization() == .authorized else { throw Problem.denied }
        try? AudioSetup.activate(.besideMusic)
        player.setQueue(with: [track.id])
        player.repeatMode = .none; player.shuffleMode = .off
        do { try await player.prepareToPlay() } catch { throw Problem.cannotPlay }
        player.play()
        playing = true; began = false; clock.reset()
        for _ in 0..<60 where player.playbackState != .playing { try? await Task.sleep(for: .milliseconds(100)) }
        guard playing else { return }
        guard player.playbackState == .playing else { stop(); throw Problem.cannotPlay }
        poll = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
    }
    private func tick() {
        guard playing else { return }
        if player.playbackState == .playing {
            began = true
            let t = player.currentPlaybackTime
            if t.isFinite { clock.report(position: t, at: Self.now) }
        } else if began { stop(); onEnd?() }
    }
    var time: Double? { clock.position(at: Self.now) }
    func seek(to t: Double) { player.currentPlaybackTime = max(0, t); clock.reset() }
    func stop() {
        poll?.invalidate(); poll = nil
        if playing { playing = false; player.stop() }
        clock.reset()
    }
}
