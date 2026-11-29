import SwiftUI

struct MiniPlayerFrame: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct PlayerPresentation: View {
    let song: Song
    let progress: CGFloat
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
                let mini = miniFrame.map { bounds[$0] } ?? (full.width < 700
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
            PlayerBackdrop(song: song)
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
