import SwiftUI

struct MiniPlayerFrames: PreferenceKey {
    var surface: Anchor<CGRect>?
    var artwork: Anchor<CGRect>?

    static var defaultValue: Self { Self() }

    static func reduce(value: inout Self, nextValue: () -> Self) {
        let next = nextValue()
        value.surface = next.surface ?? value.surface
        value.artwork = next.artwork ?? value.artwork
    }
}

struct ExpandedArtworkFrame: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct PlayerPresentation: View {
    let song: Song
    let progress: CGFloat
    let frames: MiniPlayerFrames
    let onCollapse: () -> Void
    let onPull: (DragGesture.Value) -> Void
    let onPullEnded: (DragGesture.Value) -> Void
    let onPullCancelled: () -> Void

    @Environment(MusicPlayer.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { safe in
            let insets = safe.safeAreaInsets
            GeometryReader { bounds in
                let full = CGRect(origin: .zero, size: bounds.size)
                let mini = frames.surface.map { bounds[$0] } ?? (full.width < 700
                    ? CGRect(x: 20, y: full.height - insets.bottom - 105, width: max(0, full.width - 40), height: 48)
                    : CGRect(x: 12, y: full.height - insets.bottom - 62, width: max(0, full.width - 24), height: 56))
                let phase = min(max(progress, 0), 1)
                let cardY = reduceMotion ? 0 : (1 - progress) * mini.minY
                let screenRadius: CGFloat = full.width >= 700 ? 18 : 44
                let radius = reduceMotion ? 0 : 15 + (screenRadius - 15) * min(phase / 0.3, 1)
                ZStack {
                    backdrop
                        .frame(width: full.width, height: full.height)
                        .accessibilityHidden(true)

                    NowPlayingView(onCollapse: onCollapse, onPull: onPull,
                                   onPullEnded: onPullEnded, onPullCancelled: onPullCancelled)
                        .padding(insets)
                        .modifier(PlayerPhaseOpacity(progress: progress, start: reduceMotion ? 0 : 0.06,
                                                     end: reduceMotion ? 1 : 0.42))
                        .overlayPreferenceValue(ExpandedArtworkFrame.self) { expanded in
                            if !reduceMotion, let expanded {
                                GeometryReader { geometry in
                                    let frame = geometry[expanded]
                                    let radius = frame.width <= 100 ? 8.0 : 19.0
                                    let resting = player.isPlaying || player.isPreview || frame.width <= 100
                                    let scale: CGFloat = resting ? 1 : 0.8
                                    ZStack {
                                        Artwork(url: song.artworkURL, asset: song.previewArtwork, radius: 0)
                                            .id(song.id)
                                            .transition(.opacity)
                                    }
                                        .frame(width: frame.width, height: frame.height)
                                        .clipShape(.rect(cornerRadius: radius))
                                        .shadow(color: .black.opacity(resting ? 0.36 : 0.22),
                                                radius: resting ? 24 : 12, y: resting ? 14 : 6)
                                        .scaleEffect(scale)
                                        .animation(player.isPlaying ? .spring(duration: 0.62, bounce: 0.34)
                                                                    : .spring(duration: 0.55, bounce: 0), value: player.isPlaying)
                                        .position(x: frame.midX, y: frame.midY)
                                        .animation(.easeInOut(duration: 0.28), value: song.id)
                                        // Glide between the large cover and the header thumbnail.
                                        .animation(.spring(duration: 0.5, bounce: 0.14), value: frame)
                                }
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                            }
                        }
                }
                .frame(width: full.width, height: full.height)
                .clipShape(.rect(cornerRadius: radius, style: .continuous))
                .shadow(color: .black.opacity(reduceMotion ? 0 : 0.28 * phase), radius: 18, y: -2)
                .modifier(PlayerPhaseOpacity(progress: progress, start: 0, end: reduceMotion ? 1 : 0.1))
                .offset(y: cardY)
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(player.isExpanded)
        .accessibilityHidden(!player.isExpanded)
    }

    private var backdrop: some View {
        ZStack {
            Color(red: 0.095, green: 0.10, blue: 0.14)
            Artwork(url: song.artworkURL, asset: song.previewArtwork, radius: 0)
                .scaleEffect(1.24)
                .blur(radius: 80)
                .saturation(0.92)
                .id(song.id)
                .transition(.opacity)
            LinearGradient(stops: [
                .init(color: .black.opacity(0.34), location: 0.00),
                .init(color: .black.opacity(0.20), location: 0.38),
                .init(color: .black.opacity(0.79), location: 1.00)
            ], startPoint: .top, endPoint: .bottom)
        }
        .clipped()
        .animation(.easeInOut(duration: reduceMotion ? 0.14 : 0.46), value: song.id)
    }
}

struct PlayerPhaseOpacity: AnimatableModifier {
    var progress: CGFloat
    let start: CGFloat
    let end: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let phase = min(max((progress - start) / (end - start), 0), 1)
        return content.opacity(phase * phase * (3 - 2 * phase))
    }
}

private struct PlayerSurfaceMask: Shape {
    let source: CGRect
    let target: CGRect
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let phase = min(max(progress, 0), 1)
        let radius = (1 - phase) * 15 + sin(phase * .pi) * 23
        return Path(roundedRect: source.moving(to: target, progress: phase), cornerRadius: radius)
    }
}

private extension CGRect {
    func moving(to target: CGRect, progress: CGFloat) -> CGRect {
        CGRect(x: minX + (target.minX - minX) * progress,
               y: minY + (target.minY - minY) * progress,
               width: max(0, width + (target.width - width) * progress),
               height: max(0, height + (target.height - height) * progress))
    }
}

struct PlayerPull {
    let changed: (DragGesture.Value) -> Void
    let ended: (DragGesture.Value) -> Void
}

extension EnvironmentValues {
    @Entry var playerPull: PlayerPull? = nil
}

struct PlayerPullGesture: ViewModifier {
    let changed: (DragGesture.Value) -> Void
    let ended: (DragGesture.Value) -> Void
    let cancelled: () -> Void
    @GestureState private var tracking = false

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .updating($tracking) { _, tracking, _ in tracking = true }
                .onChanged(changed)
                .onEnded(ended))
            .onChange(of: tracking) { _, tracking in
                if !tracking { cancelled() }
            }
    }
}
