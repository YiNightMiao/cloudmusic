import AVFoundation
import MediaPlayer
import Observation
import UIKit

@MainActor @Observable
final class MusicPlayer {
    private(set) var song: Song?
    private(set) var queue: [Song] = []
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var elapsed: Double = 0 {
        didSet {
            clock = (elapsed, Date(), player.timeControlStatus == .playing ? Double(player.rate) : 0)
            updateActiveLyric()
        }
    }
    private(set) var duration: Double = 0
    private(set) var lyrics: [LyricLine] = [] {
        didSet { updateActiveLyric() }
    }
    private(set) var activeLyricIndex: Int?
    private(set) var isLoadingLyrics = false
    var isExpanded = false
    var isShuffled = false
    var repeatOne = false
    var error: String?
    var isPreview: Bool { (song?.id ?? 0) < 0 }

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var clock = (elapsed: 0.0, date: Date(), rate: 0.0)
    @ObservationIgnored private var api: APIClient?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var failureObserver: NSObjectProtocol?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    @ObservationIgnored private var routeObserver: NSObjectProtocol?
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var statusObserver: NSKeyValueObservation?
    @ObservationIgnored private var remoteTargets: [(MPRemoteCommand, Any)] = []
    @ObservationIgnored private var artwork: MPMediaItemArtwork?

    init() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let elapsed = time.seconds.isFinite ? time.seconds : 0
                if self.elapsed != elapsed { self.elapsed = elapsed }
                var shouldPublish = false
                if let seconds = self.player.currentItem?.duration.seconds, seconds.isFinite, self.duration != seconds {
                    self.duration = seconds
                    shouldPublish = true
                }
                let playing = self.player.timeControlStatus != .paused
                if self.isPlaying != playing {
                    self.isPlaying = playing
                    shouldPublish = true
                }
                if shouldPublish { self.updateNowPlaying() }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, let item = notification.object as? AVPlayerItem, item === self.player.currentItem else { return }
                if self.repeatOne { self.seek(to: 0); self.player.play() }
                else { self.next() }
            }
        }
        failureObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, let item = notification.object as? AVPlayerItem, item === self.player.currentItem else { return }
                self.error = "音频播放中断，请重新播放或切换歌曲。"
                self.isPlaying = false
                self.isLoading = false
            }
        }
        interruptionObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self,
                      let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
                if type == .began {
                    self.resumeAfterInterruption = self.player.timeControlStatus != .paused
                    self.player.pause()
                    self.isPlaying = false
                    self.updateNowPlaying()
                } else {
                    let options = AVAudioSession.InterruptionOptions(rawValue: notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                    if self.resumeAfterInterruption && options.contains(.shouldResume) {
                        try? AVAudioSession.sharedInstance().setActive(true)
                        self.player.play()
                    }
                    self.resumeAfterInterruption = false
                }
            }
        }
        routeObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self,
                      let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
                self.player.pause()
                self.isPlaying = false
                self.updateNowPlaying()
            }
        }
        configureRemoteCommands()
    }

    deinit {
        loadTask?.cancel()
        lyricsTask?.cancel()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        for token in [endObserver, failureObserver, interruptionObserver, routeObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(token)
        }
        for (command, target) in remoteTargets { command.removeTarget(target) }
    }

    func play(_ song: Song, queue: [Song], api: APIClient?) {
        loadTask?.cancel()
        lyricsTask?.cancel()
        player.pause()
        player.replaceCurrentItem(with: nil)
        statusObserver = nil
        self.song = song
        self.queue = queue
        self.api = api
        elapsed = 0
        duration = song.duration
        lyrics = []
        artwork = nil
        error = nil
        isPlaying = false
        isLoading = song.id > 0
        isLoadingLyrics = song.id > 0 && api != nil
        guard song.id > 0, let api else {
            isLoading = false
            if isPreview {
                lyrics = PreviewCatalog.lyrics
                isExpanded = true
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        lyricsTask = Task { [weak self] in
            let lyrics = (try? await api.lyrics(songID: song.id)) ?? []
            guard !Task.isCancelled else { return }
            self?.lyrics = lyrics
            self?.isLoadingLyrics = false
        }
        loadTask = Task { [weak self] in
            do {
                let url = try await api.streamURL(songID: song.id)
                try Task.checkCancellation()
                guard let self else { return }
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
                try AVAudioSession.sharedInstance().setActive(true)
                let item = AVPlayerItem(url: url)
                self.player.replaceCurrentItem(with: item)
                self.statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.player.currentItem === item else { return }
                        if item.status == .failed {
                            self.error = "无法解码或加载音频，请切换歌曲后重试。"
                            self.isLoading = false
                        }
                        if item.status == .readyToPlay { self.isLoading = false }
                    }
                }
                self.player.play()
                self.updateNowPlaying()
                await self.loadArtwork(for: song)
            } catch is CancellationError { return }
            catch {
                guard let self, !Task.isCancelled else { return }
                self.error = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    func playbackTime(at date: Date) -> Double {
        let time = clock.elapsed + max(0, date.timeIntervalSince(clock.date)) * clock.rate
        return duration > 0 ? min(time, duration) : time
    }

    func togglePlayback() {
        guard !isPreview else { return }
        resumeAfterInterruption = false
        if let song, player.currentItem?.status == .failed || (player.currentItem == nil && !isLoading) {
            play(song, queue: queue, api: api)
            return
        }
        if player.rate > 0 || player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
            player.pause()
            isPlaying = false
            clock = (playbackTime(at: Date()), Date(), 0)
        } else {
            player.play()
            isPlaying = true
        }
        updateNowPlaying()
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite else { return }
        elapsed = max(0, min(seconds, duration))
        guard !isPreview else { return }
        player.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600))
        updateNowPlaying()
    }

    func next() {
        guard !queue.isEmpty, let song else { return }
        if isShuffled, queue.count > 1, let next = queue.filter({ $0.id != song.id }).randomElement() {
            play(next, queue: queue, api: api)
            return
        }
        let index = queue.firstIndex(where: { $0.id == song.id }) ?? -1
        play(queue[(index + 1) % queue.count], queue: queue, api: api)
    }

    func previous() {
        if elapsed > 3 { seek(to: 0); return }
        guard !queue.isEmpty, let song else { return }
        let index = queue.firstIndex(where: { $0.id == song.id }) ?? 0
        play(queue[(index - 1 + queue.count) % queue.count], queue: queue, api: api)
    }

    func reset() {
        loadTask?.cancel()
        lyricsTask?.cancel()
        player.pause()
        player.replaceCurrentItem(with: nil)
        statusObserver = nil
        song = nil
        queue = []
        lyrics = []
        isPlaying = false
        isLoading = false
        isLoadingLyrics = false
        isExpanded = false
        elapsed = 0
        duration = 0
        resumeAfterInterruption = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func loadArtwork(for song: Song) async {
        guard let url = song.artworkURL,
              let image = await ArtworkLoader.shared.image(for: url, pixelSize: 512),
              !Task.isCancelled else { return }
        artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        updateNowPlaying()
    }

    private func updateActiveLyric() {
        let index = LyricLine.activeIndex(in: lyrics, at: elapsed + 0.1)
        if index != activeLyricIndex { activeLyricIndex = index }
    }

    private func updateNowPlaying() {
        guard let song, !isPreview else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.name,
            MPMediaItemPropertyArtist: song.artistName,
            MPMediaItemPropertyAlbumTitle: song.album?.name ?? "",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: player.timeControlStatus == .playing ? player.rate : 0
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func configureRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()
        remoteTargets.append((commands.playCommand, commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player.play(); self?.isPlaying = true }; return .success
        }))
        remoteTargets.append((commands.pauseCommand, commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player.pause(); self?.isPlaying = false }; return .success
        }))
        remoteTargets.append((commands.nextTrackCommand, commands.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }; return .success
        }))
        remoteTargets.append((commands.previousTrackCommand, commands.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }; return .success
        }))
        remoteTargets.append((commands.changePlaybackPositionCommand, commands.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }; return .success
        }))
    }
}
