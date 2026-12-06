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
        didSet {
            observeLyricBoundaries()
            updateActiveLyric()
        }
    }
    private(set) var activeLyricIndex: Int?
    private(set) var isLoadingLyrics = false
    var isExpanded = false
    var isShuffled = false
    var repeatOne = false
    var error: String?
    var isPreview: Bool { (song?.id ?? 0) < 0 }

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private let nowPlayingSession: MPNowPlayingSession
    @ObservationIgnored private var clock = (elapsed: 0.0, date: Date(), rate: 0.0)
    @ObservationIgnored private var api: APIClient?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var lyricObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var failureObserver: NSObjectProtocol?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    @ObservationIgnored private var routeObserver: NSObjectProtocol?
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var statusObserver: NSKeyValueObservation?
    @ObservationIgnored private var playbackStatusObserver: NSKeyValueObservation?
    @ObservationIgnored private var remoteTargets: [(MPRemoteCommand, Any)] = []
    @ObservationIgnored private var artwork: MPMediaItemArtwork?

    init() {
        nowPlayingSession = MPNowPlayingSession(players: [player])
        playbackStatusObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.syncPlaybackState() }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let elapsed = time.seconds.isFinite ? time.seconds : 0
                if self.elapsed != elapsed { self.elapsed = elapsed }
                if let seconds = self.player.currentItem?.duration.seconds, seconds.isFinite, self.duration != seconds {
                    self.duration = seconds
                    self.updateNowPlaying()
                }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, let item = notification.object as? AVPlayerItem, item === self.player.currentItem else { return }
                if self.repeatOne { self.seek(to: 0); self.resumePlayback() }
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
                    self.syncPlaybackState()
                } else {
                    let options = AVAudioSession.InterruptionOptions(rawValue: notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                    if self.resumeAfterInterruption && options.contains(.shouldResume) {
                        try? AVAudioSession.sharedInstance().setActive(true)
                        self.resumePlayback()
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
                self.syncPlaybackState()
            }
        }
        configureRemoteCommands()
    }

    deinit {
        loadTask?.cancel()
        lyricsTask?.cancel()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let lyricObserver { player.removeTimeObserver(lyricObserver) }
        for token in [endObserver, failureObserver, interruptionObserver, routeObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(token)
        }
        for (command, target) in remoteTargets { command.removeTarget(target) }
    }

    /// `stream` skips the address lookup when the caller has already resolved it.
    func play(_ song: Song, queue: [Song], api: APIClient?, stream: URL? = nil) {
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
        let external = song.source != .netease
        let session = external ? ExternalAccounts.shared.cookie(for: song.source) : ""
        isLoading = song.id > 0
        isLoadingLyrics = song.id > 0 && (api != nil || external)
        guard song.id > 0, api != nil || external else {
            isLoading = false
            if isPreview {
                lyrics = PreviewCatalog.lyrics
                isExpanded = true
            }
            nowPlayingSession.nowPlayingInfoCenter.nowPlayingInfo = nil
            return
        }
        lyricsTask = Task { [weak self] in
            let lyrics = (try? await external
                ? ExternalMusic.lyrics(for: song, cookie: session)
                : api?.lyrics(songID: song.id, artistNames: song.artists.map(\.name))) ?? []
            guard !Task.isCancelled else { return }
            self?.lyrics = lyrics
            self?.isLoadingLyrics = false
        }
        loadTask = Task { [weak self] in
            do {
                let url: URL
                if let stream { url = stream }
                else if external { url = try await ExternalMusic.streamURL(for: song, cookie: session) }
                else if let api { url = try await api.streamURL(songID: song.id) }
                else { return }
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
                self.resumePlayback()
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
            syncPlaybackState()
        } else {
            resumePlayback()
        }
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite else { return }
        elapsed = max(0, min(seconds, duration))
        guard !isPreview else { return }
        // Lyric timestamps have millisecond precision, finer than the usual 600-timescale seek.
        player.seek(to: CMTime(seconds: elapsed, preferredTimescale: 1_000),
                    toleranceBefore: .zero, toleranceAfter: .zero)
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
        artwork = nil
        nowPlayingSession.nowPlayingInfoCenter.nowPlayingInfo = nil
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
        let index = LyricLine.activeIndex(in: lyrics, at: playbackTime(at: Date()))
        if index != activeLyricIndex { activeLyricIndex = index }
    }

    private func observeLyricBoundaries() {
        if let lyricObserver { player.removeTimeObserver(lyricObserver) }
        lyricObserver = nil
        let boundaries = lyrics.lazy.map(\.time).filter { $0.isFinite && $0 > 0 }
            .map { NSValue(time: CMTime(seconds: $0, preferredTimescale: 1_000)) }
        guard !boundaries.isEmpty, !isPreview else { return }
        lyricObserver = player.addBoundaryTimeObserver(forTimes: Array(boundaries), queue: .main) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let current = self.player.currentTime().seconds
                guard current.isFinite else { return }
                self.elapsed = current
            }
        }
    }

    private func resumePlayback() {
        guard player.currentItem != nil else { return }
        player.play()
        syncPlaybackState()
    }

    private func syncPlaybackState() {
        let current = player.currentTime().seconds
        let position = current.isFinite ? current : elapsed
        let rate = player.timeControlStatus == .playing ? Double(player.rate) : 0
        if elapsed != position { elapsed = position }
        clock = (position, Date(), rate)
        updateActiveLyric()
        let playing = player.timeControlStatus != .paused
        if isPlaying != playing { isPlaying = playing }
        updateNowPlaying()
        if rate > 0, !nowPlayingSession.isActive {
            nowPlayingSession.becomeActiveIfPossible(completion: nil)
        }
    }

    private func updateNowPlaying() {
        guard let song, !isPreview, player.currentItem != nil else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.name,
            MPMediaItemPropertyArtist: song.artistName,
            MPMediaItemPropertyAlbumTitle: song.album?.name ?? "",
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: playbackTime(at: Date()),
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: player.timeControlStatus == .playing ? player.rate : 0
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        nowPlayingSession.nowPlayingInfoCenter.nowPlayingInfo = info
    }

    private func configureRemoteCommands() {
        let commands = nowPlayingSession.remoteCommandCenter
        remoteTargets.append((commands.playCommand, commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resumePlayback() }; return .success
        }))
        remoteTargets.append((commands.pauseCommand, commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.player.pause()
                self?.syncPlaybackState()
            }
            return .success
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
