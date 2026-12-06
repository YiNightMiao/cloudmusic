import SwiftUI
import AVKit
import MediaPlayer

struct MiniPlayerView: View {
    var accessory = false
    var inline = false
    let tracksGeometry: Bool
    let onPull: (DragGesture.Value) -> Void
    let onPullEnded: (DragGesture.Value) -> Void
    let onPullCancelled: () -> Void
    @Environment(MusicPlayer.self) private var player

    var body: some View {
        if let song = player.song {
            HStack(spacing: 9) {
                Button { player.isExpanded = true } label: {
                    HStack(spacing: 10) {
                        cover(song)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(song.name).font(.footnote.weight(.semibold)).lineLimit(1)
                            if !inline {
                                Text(player.error ?? (player.isPreview ? "播放器预览" : song.artistName))
                                    .font(.caption2).foregroundStyle(player.error == nil ? .secondary : Theme.accent)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("展开播放器")
                .accessibilityValue("\(song.name)，\(song.artistName)")
                .modifier(MiniPullGesture(enabled: !accessory, changed: onPull, ended: onPullEnded,
                                          cancelled: onPullCancelled))
                Button { player.togglePlayback() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 19, weight: .semibold)).frame(width: 40, height: 40)
                        .contentTransition(.symbolEffect(.replace.magic(fallback: .downUp.byLayer)))
                }
                .disabled(player.isPreview)
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
                if !inline {
                    Button { player.next() } label: {
                        Image(systemName: "forward.fill").font(.system(size: 19, weight: .semibold)).frame(width: 40, height: 40)
                    }
                    .accessibilityLabel("下一首")
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .padding(.leading, accessory ? 10 : 7).padding(.trailing, 6).padding(.vertical, accessory ? 0 : 4)
            .modifier(MiniPlayerBackground(enabled: !accessory))
            .anchorPreference(key: MiniPlayerFrame.self, value: .bounds) {
                tracksGeometry ? $0 : nil
            }
            .modifier(PlayerContentFade(mini: true))
        }
    }

    @ViewBuilder
    private func cover(_ song: Song) -> some View {
        Artwork(url: song.artworkURL, asset: song.previewArtwork, radius: 6)
            .frame(width: inline ? 26 : 34, height: inline ? 26 : 34)
    }
}

@available(iOS 26.0, *)
struct AccessoryMiniPlayer: View {
    let onPull: (DragGesture.Value) -> Void
    let onPullEnded: (DragGesture.Value) -> Void
    let onPullCancelled: () -> Void
    @Environment(MusicPlayer.self) private var player
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        if player.song != nil {
            MiniPlayerView(accessory: true, inline: placement == .inline, tracksGeometry: true,
                           onPull: onPull, onPullEnded: onPullEnded,
                           onPullCancelled: onPullCancelled)
        } else {
            HStack(spacing: 10) {
                Image(systemName: "music.note")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: placement == .inline ? 26 : 34, height: placement == .inline ? 26 : 34)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                Text("未在播放").font(.footnote.weight(.semibold))
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 40, height: 40)
            }
            .padding(.leading, 10).padding(.trailing, 6)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct MiniPullGesture: ViewModifier {
    @Environment(MusicPlayer.self) private var player
    let enabled: Bool
    let changed: (DragGesture.Value) -> Void
    let ended: (DragGesture.Value) -> Void
    let cancelled: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.modifier(PlayerPullGesture(changed: changed, ended: ended, cancelled: cancelled))
        } else {
            // The tab bar accessory can drop a drag mid-flight, so swipes only act once they finish.
            content.simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { value in
                let x = value.translation.width, y = value.translation.height
                if -y > max(30, abs(x) * 1.15) {
                    player.isExpanded = true
                } else if abs(x) > max(45, abs(y) * 1.25) {
                    if x < 0 { player.next() } else { player.previous() }
                }
            })
        }
    }
}

private struct MiniPlayerBackground: ViewModifier {
    var enabled = true

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .overlay { Capsule().strokeBorder(.primary.opacity(0.07)) }
        }
    }
}

struct NowPlayingView: View {
    let onCollapse: () -> Void
    let onPull: (DragGesture.Value) -> Void
    let onPullEnded: (DragGesture.Value) -> Void
    let onPullCancelled: () -> Void
    @Environment(MusicPlayer.self) private var player
    @Environment(MusicLibrary.self) private var library
    @Environment(\.showSongDetails) private var showSongDetails
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PlayerDrag.self) private var drag
    @AccessibilityFocusState private var collapseFocused: Bool
    @Namespace private var coverTransition
    @State private var panel = Panel.artwork
    @State private var controlsHidden = false
    @State private var lyricSeekAvailableAt = Date.distantPast
    @AppStorage("showsLyricTranslation") private var showsTranslation = true
    @State private var activity = 0
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var forwardTaps = 0
    @State private var backwardTaps = 0

    private enum Panel { case artwork, lyrics, queue }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let shortLandscape = size.height < 430 && size.width > size.height
            let wide = size.width >= 740 && size.width > size.height * 0.95
            let horizontal = min(max(19, size.width * 0.05), 76)
            let gap = min(62, size.width * 0.06)

            if let song = player.song {
                VStack(spacing: shortLandscape ? 0 : 7) {
                    grabber(compact: shortLandscape, isPad: UIDevice.current.userInterfaceIdiom == .pad)
                    if wide && !shortLandscape {
                        let column = min(435, (size.width - 2 * horizontal - gap) * 0.47)
                        HStack(spacing: panel == .artwork ? 0 : gap) {
                            VStack(spacing: 12) {
                                coverSlot(song, inset: 6)
                                playback(song, compact: false, artworkInHeader: false)
                            }
                            .frame(width: column)

                            if panel != .artwork {
                                panelContent(autoHidesControls: false)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .frame(maxWidth: 1260)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if shortLandscape {
                        let available = max(0, size.width - 2 * horizontal - gap)
                        let leftWidth = min(435, available * 0.47)
                        HStack(spacing: gap) {
                            if panel == .artwork {
                                coverSlot(song, inset: 4).frame(width: leftWidth)
                                playback(song, compact: true, artworkInHeader: false)
                                    .frame(maxWidth: 410, maxHeight: .infinity)
                            } else {
                                playback(song, compact: true, artworkInHeader: true)
                                    .frame(width: leftWidth, alignment: .center)
                                panelContent(autoHidesControls: false)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .frame(maxWidth: 1260)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        VStack(spacing: 12) {
                            if panel != .artwork {
                                songHeader(song, artworkInHeader: true, phone: true)
                                    .padding(.horizontal, 12)
                                    .padding(.top, -4)
                                    .buttonStyle(PlayerPressStyle())
                                    .transition(.opacity)
                            }
                            ZStack {
                                if panel == .artwork {
                                    coverSlot(song, inset: 10)
                                        .transition(.opacity)
                                } else {
                                    panelContent(autoHidesControls: true)
                                }
                            }
                            .frame(maxHeight: .infinity)
                            .simultaneousGesture(DragGesture(minimumDistance: 0)
                                .onEnded { _ in if player.isExpanded && !drag.isActive { revealControls() } })
                            if !(controlsHidden && panel == .lyrics) {
                                playback(song, compact: size.height < 650, artworkInHeader: false, phone: true,
                                         showsHeader: panel == .artwork)
                                    .padding(.horizontal, 12)
                                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 30)))
                            }
                        }
                        .task(id: "\(panel)|\(player.isPlaying)|\(activity)") {
                            guard panel == .lyrics, player.isPlaying, !voiceOver, !switchControl,
                                  !UIAccessibility.isAssistiveTouchRunning else { return }
                            try? await Task.sleep(for: .seconds(4))
                            guard !Task.isCancelled, !drag.isActive else { return }
                            let duration = reduceMotion ? 0.15 : 0.45
                            lyricSeekAvailableAt = .now.addingTimeInterval(duration)
                            withAnimation(.easeInOut(duration: duration)) { controlsHidden = true }
                        }
                        .onChange(of: player.isPlaying) { if !player.isPlaying { revealControls() } }
                        .onChange(of: voiceOver || switchControl) { revealControls() }
                        .accessibilityAction(named: "显示播放控件") { revealControls() }
                        .frame(maxWidth: 440)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .padding(.horizontal, horizontal)
                .padding(.bottom, shortLandscape ? 2 : 6)
                .onChange(of: wide || shortLandscape) { _, alwaysShowsControls in
                    if alwaysShowsControls {
                        controlsHidden = false
                        lyricSeekAvailableAt = .distantPast
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onCollapse() }
        .onChange(of: player.isExpanded, initial: true) {
            collapseFocused = player.isExpanded
        }
    }

    private func revealControls() {
        activity += 1
        guard controlsHidden else { return }
        let duration = reduceMotion ? 0.15 : 0.3
        lyricSeekAvailableAt = .now.addingTimeInterval(duration)
        withAnimation(.easeInOut(duration: duration)) { controlsHidden = false }
    }

    private func grabber(compact: Bool, isPad: Bool) -> some View {
        Capsule()
            .fill(.white.opacity(0.46))
            .frame(width: 36, height: 5)
            .frame(maxWidth: .infinity, minHeight: compact ? 32 : 44)
            .contentShape(Rectangle())
            .modifier(PlayerPullGesture(changed: onPull, ended: onPullEnded,
                                        cancelled: onPullCancelled, tapped: onCollapse))
            .padding(.top, compact || isPad ? 0 : -14)
            .accessibilityRepresentation {
                Button("收起播放器", action: onCollapse)
                    .accessibilityFocused($collapseFocused)
            }
    }

    private func coverSlot(_ song: Song, inset: CGFloat) -> some View {
        GeometryReader { space in
            let side = max(0, min(space.size.width, space.size.height - 2 * inset))
            let playing = player.isPlaying || player.isPreview || reduceMotion
            let sideAtRest = side * (playing ? 1 : 0.8)
            artworkSlot(song, radius: 19, size: sideAtRest)
                .shadow(color: .black.opacity(0.28), radius: 16, y: 9)
                .frame(width: side, height: side)
                .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.16), value: playing)
                .position(x: space.size.width / 2, y: space.size.height / 2)
        }
        .contentShape(Rectangle())
        .modifier(PlayerPullGesture(changed: onPull, ended: onPullEnded, cancelled: onPullCancelled))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func artworkSlot(_ song: Song, radius: CGFloat, size: CGFloat) -> some View {
        if reduceMotion {
            Artwork(url: song.artworkURL, asset: song.previewArtwork, radius: radius)
                .frame(width: size, height: size)
        } else {
            Artwork(url: song.artworkURL, asset: song.previewArtwork, radius: radius)
                .matchedGeometryEffect(id: song.id, in: coverTransition)
                .frame(width: size, height: size)
        }
    }

    private func songHeader(_ song: Song, artworkInHeader: Bool, phone: Bool) -> some View {
        HStack(spacing: phone ? 13 : 10) {
            if artworkInHeader {
                artworkSlot(song, radius: 8, size: phone ? 68 : 43)
                    .transition(.opacity)
            }
            Button {
                showSongDetails(SongDetails(song: song) { player.togglePlayback() })
            } label: {
                VStack(alignment: .leading, spacing: phone && artworkInHeader ? 1 : 3) {
                    Text(song.name).font(phone ? (artworkInHeader ? .system(size: 18, weight: .bold) : .title2.bold()) : .title3.bold()).lineLimit(1)
                    Text(player.isPreview ? "播放器预览" : song.artistName)
                        .font(phone && artworkInHeader ? .body : .subheadline).foregroundStyle(.white.opacity(0.68)).lineLimit(1)
                }
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityHint("查看歌曲详情")
            .id(song.id)
            .transition(.opacity)
            Spacer(minLength: 0)
            if phone {
                Menu {
                    Button {
                        Task { await library.toggleLike(song) }
                    } label: {
                        Label(library.likedIDs.contains(song.id) ? "取消喜欢" : "喜欢",
                              systemImage: library.likedIDs.contains(song.id) ? "heart.fill" : "heart")
                    }
                    .disabled(player.isPreview || song.source != .netease || library.updatingLikes.contains(song.id))
                    Button {
                        showSongDetails(SongDetails(song: song) { player.togglePlayback() })
                    } label: {
                        Label("查看专辑与歌曲详情", systemImage: "square.stack")
                    }
                    Divider()
                    Toggle(isOn: $showsTranslation) { Label("显示歌词翻译", systemImage: "translate") }
                    Toggle(isOn: Binding(get: { player.repeatOne }, set: { player.repeatOne = $0 })) {
                        Label("单曲循环", systemImage: "repeat.1")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.bold))
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.16), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .padding(.trailing, -6)
                .accessibilityLabel("更多")
            } else {
                Button { Task { await library.toggleLike(song) } } label: {
                    Image(systemName: library.likedIDs.contains(song.id) ? "heart.fill" : "heart")
                        .font(phone ? .body.weight(.semibold) : .title3)
                        .frame(width: phone ? 34 : 44, height: phone ? 34 : 44)
                        .background(.white.opacity(phone ? 0.14 : 0), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentTransition(.symbolEffect(.replace))
                }
                .disabled(player.isPreview || song.source != .netease || library.updatingLikes.contains(song.id))
                .opacity(player.isPreview ? 0.45 : 1)
                .accessibilityLabel(library.likedIDs.contains(song.id) ? "取消喜欢" : "喜欢这首歌")
            }
        }
    }

    private func playback(_ song: Song, compact: Bool, artworkInHeader: Bool, phone: Bool = false,
                          showsHeader: Bool = true) -> some View {
        VStack(spacing: compact ? 4 : (phone ? 20 : 10)) {
            if showsHeader {
                songHeader(song, artworkInHeader: artworkInHeader, phone: phone)
            }
            if let error = player.error ?? library.error {
                Text(error).font(.caption).lineLimit(2).foregroundStyle(.white.opacity(0.76))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            PlaybackProgress()
            HStack(spacing: compact ? 15 : 24) {
                Button { backwardTaps += 1; player.previous() } label: {
                    Image(systemName: "backward.fill").font(.system(size: phone ? 29 : 27))
                        .symbolEffect(.bounce.byLayer.down, options: .speed(1.4), value: backwardTaps)
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(TransportButtonStyle())
                .frame(maxWidth: phone ? .infinity : nil)
                .accessibilityLabel("上一首")
                Button { player.togglePlayback() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: compact ? 36 : (phone ? 42 : 45), weight: .medium))
                        .contentTransition(.symbolEffect(.replace.magic(fallback: .downUp.byLayer)))
                        .frame(width: 64, height: compact ? 48 : 60)
                }
                .buttonStyle(TransportButtonStyle())
                .frame(maxWidth: phone ? .infinity : nil)
                .disabled(player.isPreview)
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
                Button { forwardTaps += 1; player.next() } label: {
                    Image(systemName: "forward.fill").font(.system(size: phone ? 29 : 27))
                        .symbolEffect(.bounce.byLayer.down, options: .speed(1.4), value: forwardTaps)
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(TransportButtonStyle())
                .frame(maxWidth: phone ? .infinity : nil)
                .accessibilityLabel("下一首")
            }
            .padding(.vertical, phone && !compact ? 10 : 0)
            VolumeSlider()
            HStack(spacing: 0) {
                panelButton(.lyrics, "quote.bubble", "歌词")
                    .frame(maxWidth: phone ? .infinity : nil)
                if !phone { Spacer() }
                AirPlayButton().frame(width: 44, height: 44).accessibilityLabel("选择音频输出设备")
                    .frame(maxWidth: phone ? .infinity : nil)
                if !phone { Spacer() }
                panelButton(.queue, "list.bullet", "播放队列")
                    .frame(maxWidth: phone ? .infinity : nil)
            }
            .padding(.horizontal, phone ? 0 : 3)
            .opacity(phone ? 0.8 : 1)
        }
        .buttonStyle(PlayerPressStyle())
        .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.23), value: song.id)
        .transition(.opacity)
    }

    private func panelButton(_ item: Panel, _ symbol: String, _ label: String) -> some View {
        Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(duration: 0.40, bounce: 0.06)) {
                panel = panel == item ? .artwork : item
                controlsHidden = false
            }
        } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(panel == item ? .black.opacity(0.62) : .white.opacity(0.70))
                .frame(width: 38, height: 38)
                .background(panel == item ? .white.opacity(0.72) : .clear, in: Circle())
                .frame(width: 46, height: 44)
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(panel == item ? .isSelected : [])
    }

    private func panelContent(autoHidesControls: Bool) -> some View {
        ZStack {
            if panel == .lyrics {
                LyricsView(controlsHidden: autoHidesControls && controlsHidden,
                           seekAvailableAt: autoHidesControls ? lyricSeekAvailableAt : .distantPast)
                    .id(player.song?.id)
                    .environment(\.playerPull, PlayerPull(changed: onPull, ended: onPullEnded, cancelled: onPullCancelled))
                    .transition(panelTransition(edge: .leading))
            } else if panel == .queue {
                QueueView()
                    .transition(panelTransition(edge: .trailing))
            }
        }
    }

    private func panelTransition(edge: Edge) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let direction: CGFloat = edge == .leading ? -15 : 15
        return .opacity.combined(with: .offset(x: direction, y: 6))
    }
}

private struct PlaybackProgress: View {
    @Environment(MusicPlayer.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrubbing = false
    @State private var scrubPosition = 0.0

    var body: some View {
        let current = scrubbing ? scrubPosition : player.elapsed
        let duration = player.duration
        let fraction = duration > 0 ? min(max(current / duration, 0), 1) : 0
        return VStack(spacing: 2) {
            ElasticSlider(value: fraction, valueAnimation: .linear(duration: 0.25),
                          accessibilityStep: duration > 0 ? 10 / duration : 0.05,
                          onEditingChanged: { editing in
                              if editing {
                                  scrubPosition = player.elapsed
                                  scrubbing = true
                              } else {
                                  player.seek(to: scrubPosition)
                                  scrubbing = false
                              }
                          },
                          onChange: { scrubPosition = $0 * duration })
                .id(player.song?.id)
                .disabled(duration <= 0)
                .onChange(of: player.song?.id) { scrubbing = false }
                .accessibilityLabel("播放进度")
                .accessibilityValue("\(formatTime(current))，总计 \(formatTime(duration))")

            HStack {
                Text(formatTime(current))
                Spacer()
                Text("−" + formatTime(max(0, player.duration - current)))
            }
            .font(.caption2.monospacedDigit().weight(scrubbing ? .semibold : .regular))
            .foregroundStyle(.white.opacity(scrubbing ? 0.92 : 0.6))
            .offset(y: scrubbing && !reduceMotion ? 4 : 0)
            .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.2), value: scrubbing)
            .accessibilityHidden(true)
        }
    }
}

private struct PlayerPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.62 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.23, bounce: 0.22), value: configuration.isPressed)
    }
}

private struct TransportButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .scaleEffect(pressed && !reduceMotion ? 0.84 : 1)
            .opacity(pressed ? 0.8 : 1)
            .background {
                Circle()
                    .fill(.white.opacity(pressed ? 0.13 : 0))
                    .padding(-6)
                    .scaleEffect(pressed || reduceMotion ? 1 : 0.6)
            }
            .contentShape(Rectangle())
            .animation(pressed ? .easeOut(duration: 0.1) : .spring(duration: 0.42, bounce: 0.32), value: pressed)
    }
}

private struct QueueView: View {
    @Environment(MusicPlayer.self) private var player
    @Environment(MusicLibrary.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                modeCapsule("shuffle", on: player.isShuffled, label: "随机播放") { player.isShuffled.toggle() }
                modeCapsule(player.repeatOne ? "repeat.1" : "repeat", on: player.repeatOne,
                            label: player.repeatOne ? "单曲循环，轻点切换为列表循环" : "列表循环，轻点切换为单曲循环") {
                    player.repeatOne.toggle()
                }
            }
            .buttonStyle(PlayerPressStyle())
            Text("接下来播放").font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(player.queue.enumerated()), id: \.offset) { _, song in
                            SongRow(song: song, isCurrent: player.song?.id == song.id) {
                                player.play(song, queue: player.queue, api: library.api)
                            }
                            if song.id == player.song?.id {
                                Color.clear.frame(height: 0).id("playing")
                            }
                            Divider().overlay(.white.opacity(0.08)).padding(.leading, 61)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.top)
                .onAppear { proxy.scrollTo("playing", anchor: .center) }
                .onChange(of: player.song?.id) {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.03)) {
                        proxy.scrollTo("playing", anchor: .center)
                    }
                }
            }
        }
        .padding(.horizontal, 3)
    }

    private func modeCapsule(_ symbol: String, on: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(on ? .black.opacity(0.65) : .white.opacity(0.75))
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(.white.opacity(on ? 0.78 : 0.14), in: Capsule())
                .animation(.easeInOut(duration: 0.2), value: on)
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct LyricsView: View {
    var controlsHidden = false
    var seekAvailableAt = Date.distantPast
    @Environment(MusicPlayer.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("showsLyricTranslation") private var showsTranslation = true
    @State private var heights: [Int: CGFloat] = [:]
    @State private var manualOffset: CGFloat?
    @State private var dragBase: CGFloat?
    @State private var gliding = false
    @State private var resumeToken = 0
    @State private var pressedIndex: Int?
    @State private var pullingPlayer = false
    @State private var canSeekAtTouchStart: Bool?
    @GestureState private var trackingDrag = false
    @Environment(\.playerPull) private var playerPull

    private let spacing: CGFloat = 2

    var body: some View {
        if player.lyrics.isEmpty {
            Group {
                if player.isLoadingLyrics {
                    MusicLoadingIndicator()
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "quote.bubble").font(.largeTitle)
                        Text("暂无同步歌词").font(.headline)
                    }
                    .foregroundStyle(.white.opacity(0.64))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 6) {
            GeometryReader { geometry in
                let anchor = geometry.size.height * 0.16
                let tops = lineTops()
                let active = player.activeLyricIndex
                let activeTop = active.flatMap { tops.indices.contains($0) ? tops[$0] : nil } ?? 0
                let firstTime = player.lyrics.first?.time ?? 0
                let intro = active == nil && firstTime >= 2
                let follow = anchor - activeTop + (intro ? 46 : 0)
                let pace = linePace(active)
                let offset = manualOffset ?? follow
                let lastTop = tops.last ?? 0
                let contentBottom = lastTop + (heights[player.lyrics.count - 1] ?? 56)
                // Short viewports must still be able to reveal the whole of a tall final row.
                let lower = min(anchor - lastTop, geometry.size.height - contentBottom - 24)
                let measured = player.lyrics.indices.allSatisfy { heights[$0] != nil }
                let fontSize: CGFloat = geometry.size.width < 500 ? 33 : 36

                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(player.lyrics.indices, id: \.self) { index in
                        let line = player.lyrics[index]
                        let end = index + 1 < player.lyrics.count ? player.lyrics[index + 1].time : player.duration
                        let distance = index - (active ?? -1)
                        let pressed = pressedIndex == index
                        let rowTop = tops[index] + offset
                        let rowBottom = rowTop + (heights[index] ?? 56)
                        let visible = rowBottom >= -geometry.size.height && rowTop <= 2 * geometry.size.height
                        let depth = pressed || !visible || reduceMotion || manualOffset != nil ? 0 : abs(distance)
                        let style = lyricDepthStyle(depth)
                        lyricLine(line, distance: distance, pressed: pressed, fontSize: fontSize,
                                  duration: lineDuration(index), end: end)
                            .padding(.horizontal, 12)
                            .padding(.vertical, fontSize * 0.3)
                            .background {
                                RoundedRectangle(cornerRadius: fontSize * 0.3, style: .continuous)
                                    .fill(.white.opacity(pressed ? 0.14 : 0))
                                    .animation(.easeOut(duration: pressed ? 0.1 : 0.25), value: pressed)
                            }
                            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: fontSize * 0.3, style: .continuous))
                            .hoverEffect(.highlight)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { jump(to: line.time) }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[index] = $0 }
                        .animation(!pressed && abs(distance) <= 10 ? appearance(distance) : nil) { row in
                            row.blur(radius: style.blur * fontSize / 33)
                                .opacity(style.opacity)
                                .scaleEffect(distance == 0 || reduceMotion ? 1 : 0.97,
                                             anchor: line.vocalPart == .second ? .trailing : .leading)
                        }
                        .accessibilityHidden(!visible)
                        .accessibilityAddTraits(distance == 0 ? .isSelected : [])
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .overlay(alignment: .topLeading) {
                    if intro {
                        IntroDots(duration: firstTime)
                            .padding(.horizontal, 12)
                            .frame(height: 46)
                            .offset(y: -46)
                            .transition(.opacity)
                            .accessibilityHidden(true)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: intro)
                // A single spring retargets from the current position when another lyric starts mid-scroll.
                // Let the row emphasis stagger independently, while the measured row spacing stays intact.
                .geometryGroup()
                .offset(y: offset)
                .animation(measured ? scrollAnimation(pace: pace) : nil, value: offset)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                .clipped()
                .contentShape(Rectangle())
                .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($trackingDrag) { _, tracking, _ in tracking = true }
                    .onChanged { value in
                        if canSeekAtTouchStart == nil {
                            // Wake taps and taps during the control transition must not select a moving row.
                            canSeekAtTouchStart = !controlsHidden && Date.now >= seekAvailableAt
                        }
                        let moved = abs(value.translation.height) > 8 || abs(value.translation.width) > 8
                        if dragBase == nil && !moved {
                            guard canSeekAtTouchStart == true else { return }
                            if pressedIndex == nil {
                                let y = value.startLocation.y - geometry.frame(in: .global).minY
                                pressedIndex = lineIndex(at: y, tops: tops, offset: offset)
                            }
                            return
                        }
                        pressedIndex = nil
                        if pullingPlayer {
                            playerPull?.changed(value)
                            return
                        }
                        if dragBase == nil, let playerPull, value.translation.height > abs(value.translation.width),
                           (manualOffset ?? follow) >= anchor - 1 {
                            pullingPlayer = true
                            playerPull.changed(value)
                            return
                        }
                        if dragBase == nil {
                            dragBase = manualOffset ?? follow
                            gliding = false
                            resumeToken += 1
                        }
                        manualOffset = rubberBand(dragBase! + value.translation.height, lower: lower, upper: anchor)
                    }
                    .onEnded { value in
                        defer { canSeekAtTouchStart = nil }
                        if pullingPlayer {
                            pullingPlayer = false
                            playerPull?.ended(value)
                            return
                        }
                        guard dragBase != nil else {
                            if canSeekAtTouchStart == true, !controlsHidden, Date.now >= seekAvailableAt,
                               let index = pressedIndex {
                                jump(to: player.lyrics[index].time)
                            }
                            pressedIndex = nil
                            return
                        }
                        let target = (dragBase ?? offset) + value.predictedEndTranslation.height
                        dragBase = nil
                        gliding = true
                        manualOffset = min(max(target, lower), anchor)
                        resumeToken += 1
                    })
                .onChange(of: trackingDrag) { _, tracking in
                    guard !tracking else { return }
                    canSeekAtTouchStart = nil
                    if pullingPlayer {
                        pullingPlayer = false
                        playerPull?.cancelled()
                    }
                    if dragBase != nil {
                        dragBase = nil
                        resumeToken += 1
                    }
                    pressedIndex = nil
                }
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 28)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 56)
                    }
                }
            }
                if player.lyrics.contains(where: { $0.translation != nil }) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) { showsTranslation.toggle() }
                    } label: {
                        Image(systemName: "translate")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(showsTranslation ? .black.opacity(0.65) : .white.opacity(0.85))
                            .frame(width: 38, height: 38)
                            .background(.white.opacity(showsTranslation ? 0.78 : 0.18), in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("显示歌词翻译")
                    .accessibilityAddTraits(showsTranslation ? .isSelected : [])
                }
            }
            .task(id: resumeToken) {
                guard manualOffset != nil, dragBase == nil else { return }
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled, dragBase == nil else { return }
                resume()
            }
        }
    }

    @ViewBuilder
    private func lyricLine(_ line: LyricLine, distance: Int, pressed: Bool, fontSize: CGFloat,
                           duration: Double, end: Double) -> some View {
        let isActive = distance == 0
        let rightAligned = line.vocalPart == .second
        VStack(alignment: rightAligned ? .trailing : .leading, spacing: 3) {
            Group {
                if reduceMotion {
                    Text(line.text)
                        .foregroundStyle(.white.opacity(isActive || pressed ? 1 : 0.34))
                } else {
                    KaraokeText(line: line, estimatedDuration: duration, distance: distance, end: end, pressed: pressed)
                        .foregroundStyle(.white)
                }
            }
            .font(.system(size: fontSize, weight: .bold).leading(.tight))
            .tracking(-fontSize * 0.02)

            if showsTranslation, let translation = line.translation {
                Text(translation)
                    .font(.system(size: fontSize * 0.6, weight: .semibold).leading(.tight))
                    .foregroundStyle(.white.opacity(isActive || pressed ? 0.68 : 0.26))
            }
        }
        .multilineTextAlignment(rightAligned ? .trailing : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(rightAligned ? .leading : .trailing, fontSize * 1.1)
        .frame(maxWidth: .infinity, alignment: rightAligned ? .trailing : .leading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: isActive)
    }

    private func lineIndex(at y: CGFloat, tops: [CGFloat], offset: CGFloat) -> Int? {
        tops.indices.first { index in
            let top = tops[index] + offset
            return y >= top && y < top + (heights[index] ?? 56)
        }
    }

    private func lineTops() -> [CGFloat] {
        var tops: [CGFloat] = []
        tops.reserveCapacity(player.lyrics.count)
        var y: CGFloat = 0
        for index in player.lyrics.indices {
            tops.append(y)
            y += (heights[index] ?? 56) + spacing
        }
        return tops
    }

    // Keep the nearest lines readable while letting more distant lines recede into the artwork.
    private func lyricDepthStyle(_ depth: Int) -> (blur: CGFloat, opacity: Double) {
        switch depth {
        case 0: (0, 1)
        case 1: (2.4, 0.76)
        case 2: (3.3, 0.62)
        default: (4, 0.52)
        }
    }

    private func appearance(_ distance: Int) -> Animation? {
        guard !reduceMotion else { return .easeOut(duration: 0.15) }
        if distance == 0 { return .easeOut(duration: 0.28) }
        return .easeInOut(duration: 0.45).delay(stagger(distance))
    }

    private func scrollAnimation(pace: Double) -> Animation? {
        if dragBase != nil { return nil }
        if reduceMotion { return .easeOut(duration: 0.2) }
        if gliding { return .spring(duration: 0.85, bounce: 0) }
        return .spring(duration: pace, bounce: 0)
    }

    private func lineDuration(_ index: Int) -> Double {
        let lyrics = player.lyrics
        let line = lyrics[index]
        let gap = index + 1 < lyrics.count ? lyrics[index + 1].time - line.time : 6
        return min(max(gap * 0.92, 0.4), max(1.2, Double(line.text.count) * 0.42))
    }

    // Quick lines scroll briskly; long, slow lines ease in more gently.
    private func linePace(_ active: Int?) -> Double {
        guard let active, player.lyrics.indices.contains(active) else { return 0.6 }
        return min(max(0.34 + lineDuration(active) * 0.075, 0.38), 0.78)
    }

    private func stagger(_ distance: Int) -> Double {
        Double(min(max(distance + 1, 0), 8)) * 0.04
    }

    private func rubberBand(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        if value > upper { return upper + (value - upper) * 0.32 }
        if value < lower { return lower - (lower - value) * 0.32 }
        return value
    }

    private func jump(to time: Double) {
        player.seek(to: time)
        resume()
    }

    private func resume() {
        dragBase = nil
        gliding = true
        manualOffset = nil
        resumeToken += 1
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if manualOffset == nil { gliding = false }
        }
    }
}

private struct IntroDots: View {
    let duration: Double
    @Environment(MusicPlayer.self) private var player
    @Environment(PlayerDrag.self) private var drag

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: drag.isActive || !player.isExpanded || !player.isPlaying)) { context in
            let time = player.playbackTime(at: context.date)
            let progress = min(max(time / max(duration, 0.1), 0), 1) * 3
            let breath = 1 + 0.06 * sin(time * 2.2)
            HStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(.white.opacity(0.3 + 0.7 * min(max(progress - Double(index), 0), 1)))
                        .frame(width: 11, height: 11)
                }
            }
            .scaleEffect(breath, anchor: .leading)
        }
    }
}

private struct KaraokeTiming: TextAttribute {
    let index: Int
    let word: LyricWord
}

private struct KaraokeText: View {
    let line: LyricLine
    let estimatedDuration: Double
    let distance: Int
    let end: Double
    let pressed: Bool
    @Environment(MusicPlayer.self) private var player
    @Environment(PlayerDrag.self) private var drag

    var body: some View {
        let text = timedText
        let active = distance == 0
        let ticking = active && !drag.isActive && player.isExpanded && player.isPlaying
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !ticking)) { context in
            let time = active
                ? (player.isPlaying ? player.playbackTime(at: context.date) : player.elapsed)
                : (distance < 0 ? end : line.time)
            text.textRenderer(KaraokeRenderer(time: time, pressed: pressed, emphasis: active ? 1 : 0))
        }
    }

    private var timedText: Text {
        line.karaokeSegments(estimatedDuration: estimatedDuration).enumerated().reduce(Text(verbatim: "")) { text, entry in
            let (index, word) = entry
            return text + Text(verbatim: word.text)
                .customAttribute(KaraokeTiming(index: index, word: word))
        }
    }
}

private struct KaraokeRenderer: TextRenderer {
    let time: Double
    let pressed: Bool
    var emphasis: CGFloat
    var animatableData: CGFloat {
        get { emphasis }
        set { emphasis = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if emphasis <= 0 || pressed {
            var base = context
            if !pressed { base.opacity *= 0.34 }
            for line in layout { base.draw(line) }
            return
        }
        // A timed word can wrap across visual lines or split into multiple font runs.
        var wordLengths: [Int: Int] = [:]
        for line in layout {
            for run in line {
                if let timing = run[KaraokeTiming.self] {
                    wordLengths[timing.index, default: 0] += run.count
                }
            }
        }

        var consumed: [Int: Int] = [:]
        for line in layout {
            for run in line {
                guard let timing = run[KaraokeTiming.self], run.count > 0 else {
                    context.draw(run)
                    continue
                }
                let preceding = consumed[timing.index, default: 0]
                consumed[timing.index] = preceding + run.count
                let progress = timing.word.progress(at: time)
                let revealed = progress * Double(wordLengths[timing.index, default: run.count]) - Double(preceding)
                draw(run, revealed: revealed, duration: timing.word.duration,
                     wordLength: wordLengths[timing.index, default: run.count], in: context)
            }
        }
    }

    private func draw(_ run: Text.Layout.Run, revealed: Double, duration: Double,
                      wordLength: Int, in context: GraphicsContext) {
        let ascent = run.typographicBounds.ascent
        let secondsPerGlyph = duration / Double(wordLength)
        let sustained = min(max((secondsPerGlyph - 0.06) / 0.2, 0), 1)
        let lift = min(3.2, ascent * 0.10) * emphasis * CGFloat(0.32 + 0.68 * sustained)
        let bright = 0.34 + 0.66 * emphasis
        let dimOpacity = 0.34 + 0.07 * emphasis
        if revealed >= Double(run.count) {
            var raised = context
            raised.translateBy(x: 0, y: -lift)
            raised.opacity *= bright
            raised.draw(run)
        } else if revealed <= 0 {
            var dim = context
            dim.opacity *= dimOpacity
            dim.draw(run)
        } else {
            let index = Int(revealed)
            let glyph = run[run.startIndex + index].typographicBounds.rect
            let direction: CGFloat = run.layoutDirection == .rightToLeft ? -1 : 1
            let start = direction > 0 ? glyph.minX : glyph.maxX
            let progress = CGFloat(revealed - Double(index))
            // Size the feather from the font so it stays steady as the edge crosses letters.
            let feather = min(22, max(8, ascent * 0.65))
            let overlap = min(2.5, max(0, 0.22 * Double(wordLength) / max(0.01, duration) - 1))
            let edge = start + direction * (glyph.width * progress
                + (index == 0 ? -feather / 2 * (1 - progress) : 0)
                + (index == run.count - 1 ? feather / 2 * progress : 0))
            context.drawLayer { layer in
                layer.clipToLayer { glyphs in
                    let current = run.startIndex + index
                    if current > run.startIndex {
                        var sung = glyphs
                        sung.translateBy(x: 0, y: -lift)
                        sung.draw(run[run.startIndex..<current])
                    }
                    let movingEnd = min(run.endIndex, run.startIndex + Int(ceil(revealed + overlap)))
                    for index in current..<movingEnd {
                        let glyphIndex = Double(index - run.startIndex)
                        let start = max(0, glyphIndex - overlap)
                        let liftPhase = CGFloat((revealed - start) / (glyphIndex + 1 - start))
                        var singing = glyphs
                        singing.translateBy(x: 0, y: -lift * liftPhase * liftPhase * (3 - 2 * liftPhase))
                        singing.draw(run[index])
                    }
                    if movingEnd < run.endIndex { glyphs.draw(run[movingEnd..<run.endIndex]) }
                }
                layer.fill(Path(run.typographicBounds.rect.insetBy(dx: -8, dy: -8)), with: .linearGradient(
                    Gradient(colors: [.white.opacity(bright), .white.opacity(dimOpacity)]),
                    startPoint: CGPoint(x: edge - direction * feather / 2, y: 0),
                    endPoint: CGPoint(x: edge + direction * feather / 2, y: 0)
                ))
            }
        }
    }
}

private struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(Theme.accent)
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
