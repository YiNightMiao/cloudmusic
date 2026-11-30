import SwiftUI

// Only the transition modifiers need the per-sample translation. Keep the tab
// and player view hierarchies independent of it.
@Observable
final class PlayerDrag {
    var progress: CGFloat? {
        didSet {
            let active = progress != nil
            if active != isActive { isActive = active }
        }
    }
    private(set) var isActive = false
}

struct MiniPlayerFrame: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct PlayerPresentation: View {
    let song: Song
    let miniFrame: Anchor<CGRect>?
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
                let miniY = miniFrame.map { bounds[$0].minY }
                    ?? full.height - insets.bottom - (full.width < 700 ? 105 : 62)
                ZStack {
                    backdrop
                        .frame(width: full.width, height: full.height)
                        .accessibilityHidden(true)

                    NowPlayingView(onCollapse: onCollapse, onPull: onPull,
                                   onPullEnded: onPullEnded, onPullCancelled: onPullCancelled)
                        .padding(insets)
                        .modifier(PlayerContentFade())
                }
                .frame(width: full.width, height: full.height)
                .modifier(PlayerCardMotion(miniY: miniY, screenRadius: full.width >= 700 ? 18 : 44))
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(player.isExpanded)
        .accessibilityHidden(!player.isExpanded)
    }

    private var backdrop: some View {
        ZStack {
            Color(red: 0.095, green: 0.10, blue: 0.14)
            PlayerBackdrop(song: song)
                .id(song.id)
                .transition(.opacity)
            LinearGradient(stops: [
                .init(color: .black.opacity(0.37), location: 0),
                .init(color: .black.opacity(0.45), location: 0.38),
                .init(color: .black.opacity(0.58), location: 0.74),
                .init(color: .black.opacity(0.69), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
        .clipped()
        .animation(.easeInOut(duration: reduceMotion ? 0.14 : 0.46), value: song.id)
    }
}

private struct PlayerCardMotion: ViewModifier {
    let miniY: CGFloat
    let screenRadius: CGFloat
    @Environment(PlayerDrag.self) private var drag
    @Environment(MusicPlayer.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let phase = drag.progress ?? (player.isExpanded ? 1.0 : 0.0)
        return content.modifier(PlayerCardTransform(phase: phase, miniY: miniY,
                                                    screenRadius: screenRadius, reduceMotion: reduceMotion))
    }
}

private struct PlayerCardTransform: AnimatableModifier {
    var phase: CGFloat
    let miniY: CGFloat
    let screenRadius: CGFloat
    let reduceMotion: Bool

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func body(content: Content) -> some View {
        let phase = min(max(phase, 0), 1)
        let rounding = min(phase / 0.4, 1)
        let radius = reduceMotion ? 0 : 15 + (screenRadius - 15) * rounding * rounding * (3 - 2 * rounding)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .clipShape(shape)
            .background {
                // Use the card's shape for the shadow instead of sampling its live text and effects.
                if !reduceMotion { shape.fill(.black.opacity(0.28 * phase)).shadow(radius: 18, y: -2) }
            }
            .opacity(playerFade(progress: phase, start: 0, end: reduceMotion ? 1 : 0.18))
            .offset(y: reduceMotion ? 0 : (1 - phase) * miniY)
    }
}

struct PlayerUnderlayMotion: ViewModifier {
    @Environment(PlayerDrag.self) private var drag
    @Environment(MusicPlayer.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let phase = reduceMotion ? 0 : (drag.progress ?? (player.isExpanded ? 1.0 : 0.0))
        content
            .overlay {
                Color.black.opacity(0.32 * phase)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            .mask {
                RoundedRectangle(cornerRadius: 40 * min(phase * 4, 1), style: .continuous)
                    .ignoresSafeArea()
            }
            .scaleEffect(1 - 0.065 * phase)
    }
}

struct PlayerContentFade: ViewModifier {
    var mini = false
    @Environment(PlayerDrag.self) private var drag
    @Environment(MusicPlayer.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let phase = drag.progress ?? (player.isExpanded ? 1.0 : 0.0)
        content.modifier(PlayerPhaseOpacity(
            progress: mini ? 1 - phase : phase,
            start: mini ? (reduceMotion ? 0 : 0.67) : (reduceMotion ? 0 : 0.06),
            end: mini || reduceMotion ? 1 : 0.42
        ))
    }
}

private struct PlayerBackdrop: View {
    let song: Song
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geometry in
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .transition(.opacity)
            }
        }
        .task {
            let result = await ArtworkLoader.shared.playerBackdrop(url: song.artworkURL, asset: song.previewArtwork)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { image = result }
        }
    }
}

private struct PlayerPhaseOpacity: AnimatableModifier {
    var progress: CGFloat
    let start: CGFloat
    let end: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(playerFade(progress: progress, start: start, end: end))
    }
}

private func playerFade(progress: CGFloat, start: CGFloat, end: CGFloat) -> CGFloat {
    let phase = min(max((progress - start) / (end - start), 0), 1)
    return phase * phase * (3 - 2 * phase)
}

struct PlayerPull {
    let changed: (DragGesture.Value) -> Void
    let ended: (DragGesture.Value) -> Void
    let cancelled: () -> Void
}

extension EnvironmentValues {
    @Entry var playerPull: PlayerPull? = nil
}

struct PlayerPullGesture: ViewModifier {
    let changed: (DragGesture.Value) -> Void
    let ended: (DragGesture.Value) -> Void
    let cancelled: () -> Void
    var tapped: (() -> Void)? = nil
    @GestureState private var tracking = false

    func body(content: Content) -> some View {
        let pull = DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($tracking) { _, tracking, _ in tracking = true }
            .onChanged(changed)
            .onEnded(ended)
        Group {
            if let tapped {
                content.gesture(pull.exclusively(before: TapGesture().onEnded { tapped() }))
            } else {
                content.simultaneousGesture(pull)
            }
        }
            .onChange(of: tracking) { _, tracking in
                if !tracking { cancelled() }
            }
    }
}
