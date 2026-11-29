import Foundation
import Observation
import WatchConnectivity

@MainActor
final class WatchBridge: NSObject, WCSessionDelegate {
    private weak var player: MusicPlayer?
    private weak var library: MusicLibrary?
    private var lastSent: (state: String, elapsed: Double, date: Date, playing: Bool)?

    func start(player: MusicPlayer, library: MusicLibrary) {
        guard WCSession.isSupported(), self.player == nil else { return }
        self.player = player
        self.library = library
        WCSession.default.delegate = self
        WCSession.default.activate()
        observe()
    }

    private func observe() {
        withObservationTracking {
            _ = player?.song
            _ = player?.isPlaying
            _ = player?.duration
            _ = player?.elapsed
            _ = library?.userPlaylists
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.push()
                self?.observe()
            }
        }
    }

    private func push() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let player, let library else { return }
        let song = player.song
        let playlists = library.userPlaylists.prefix(300)
        let state = "\(song?.id ?? 0)|\(player.isPlaying)|\(player.duration)|\(playlists.map { "\($0.id):\($0.name)" })"
        let now = Date()
        if let lastSent, lastSent.state == state {
            let expected = lastSent.elapsed + (lastSent.playing ? now.timeIntervalSince(lastSent.date) : 0)
            if abs(player.elapsed - expected) < 1.5 { return }
        }
        let context: [String: Any] = [
            "title": song?.name ?? "",
            "artist": song?.artistName ?? "",
            "artwork": song?.artworkURL?.absoluteString ?? "",
            "isPlaying": player.isPlaying,
            "elapsed": player.elapsed,
            "duration": player.duration,
            "stamp": now.timeIntervalSince1970,
            "playlists": playlists.map { ["id": $0.id, "name": $0.name] }
        ]
        do {
            try session.updateApplicationContext(context)
            lastSent = (state, player.elapsed, now, player.isPlaying)
        } catch {
            lastSent = nil
        }
    }

    private func handle(_ command: String?, playlistID: Int?) {
        guard let player, let library else { return }
        switch command {
        case "toggle": player.togglePlayback()
        case "next": player.next()
        case "previous": player.previous()
        case "playPlaylist":
            guard let playlistID, let api = library.api else { return }
            Task {
                guard let songs = try? await api.songs(playlistID: playlistID),
                      let first = songs.first else { return }
                player.play(first, queue: songs, api: api)
            }
        default: break
        }
        lastSent = nil
        push()
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let command = message["command"] as? String
        let id = message["id"] as? Int
        Task { @MainActor in self.handle(command, playlistID: id) }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.push() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.push() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
