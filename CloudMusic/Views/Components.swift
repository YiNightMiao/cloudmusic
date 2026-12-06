import SwiftUI

enum Theme {
    static let accent = Color(red: 0.94, green: 0.20, blue: 0.32)
    static let background = Color(uiColor: .systemBackground)
    static let secondary = Color(uiColor: .secondarySystemBackground)
}

struct Artwork: View {
    var url: URL?
    var asset: String?
    var radius: CGFloat = 10
    var pixelSize = 512

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let asset {
                    Image(asset).resizable().scaledToFill()
                } else {
                    RemoteArtwork(url: url, pixelSize: pixelSize) { placeholder }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Theme.accent.opacity(0.16), .purple.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.note").font(.largeTitle).foregroundStyle(Theme.accent.opacity(0.6))
        }
    }
}

private struct RemoteArtwork<Placeholder: View>: View {
    let url: URL?
    let pixelSize: Int
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var loaded: (url: URL, image: UIImage)?

    var body: some View {
        let image = url.flatMap { url in
            loaded?.url == url ? loaded?.image : ArtworkLoader.shared.cachedImage(for: url, pixelSize: pixelSize)
        }
        Color.clear
            .overlay { placeholder() }
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                }
            }
            .task(id: url) {
                guard let url, image == nil else { return }
                let fetched = await ArtworkLoader.shared.image(for: url, pixelSize: pixelSize)
                guard !Task.isCancelled, let fetched else { return }
                withAnimation(.easeOut(duration: 0.32)) { loaded = (url, fetched) }
            }
    }
}

extension View {
    /// Keeps scrolled content from colliding with the status bar on pages without a navigation bar.
    @ViewBuilder func statusBarScrim(_ enabled: Bool) -> some View {
        if enabled {
            if #available(iOS 26.0, *) {
                scrollEdgeEffectStyle(.soft, for: .top)
            } else {
                self
            }
        } else {
            self
        }
    }
}

struct PageHeader: View {
    let title: String
    @Environment(MusicLibrary.self) private var library

    var body: some View {
        HStack {
            Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            Button { library.showSettings = true } label: {
                AccountAvatar(url: secureArtworkURL(library.profile?.avatarUrl))
                    .scaleEffect(1.2)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("账号与连接设置")
        }
    }
}

struct AccountAvatar: View {
    let url: URL?

    var body: some View {
        RemoteArtwork(url: url, pixelSize: 160) {
            Image(systemName: "person.crop.circle").font(.title3)
        }
        .frame(width: 30, height: 30)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

struct MusicLoadingIndicator: View {
    var title: LocalizedStringKey? = nil
    @State private var visible = false

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            if let title { Text(title).font(.subheadline).foregroundStyle(.secondary) }
        }
        .opacity(visible ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title ?? "正在载入")
        .accessibilityHidden(!visible)
        .task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) { visible = true }
        }
    }
}

struct PlaylistCard: View {
    let playlist: Playlist

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Artwork(url: playlist.artworkURL, asset: playlist.previewArtwork)
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .bottomLeading) {
                    if playlist.previewArtwork != nil {
                        Image(systemName: "waveform").font(.title2.bold()).foregroundStyle(.white)
                            .padding(14)
                    }
                }
            Text(playlist.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            if let count = playlist.trackCount {
                Text("\(count) 首歌曲").font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}

struct SongRow: View {
    let song: Song
    var isCurrent = false
    var action: () -> Void
    @Environment(\.showSongDetails) private var showSongDetails

    var body: some View {
        HStack(spacing: 13) {
            Artwork(url: song.artworkURL, asset: song.previewArtwork, radius: 6, pixelSize: 160)
                .frame(width: 48, height: 48)
            // Details load from NetEase, which knows nothing about a song found on another service.
            Button { song.source == .netease ? showSongDetails(SongDetails(song: song, play: action)) : action() } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.name).font(.body).foregroundStyle(isCurrent ? Theme.accent : .primary).lineLimit(1)
                    Text(song.artistName).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(song.name)，\(song.artistName)")
            .accessibilityHint(song.source == .netease ? "查看歌曲详情" : "在网易云查找并播放")
            if song.duration > 0 {
                Text(formatTime(song.duration)).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
            }
            Button(action: action) {
                Image(systemName: isCurrent ? "waveform" : "play.fill")
                    .font(.subheadline)
                    .foregroundStyle(isCurrent ? Theme.accent : .secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("播放 \(song.name)")
        }
        .padding(.vertical, 7)
        .buttonStyle(.plain)
    }
}

struct SectionHeading: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.title2.bold())
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ErrorNotice: View {
    let message: String
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(message, systemImage: "exclamationmark.circle")
                .font(.subheadline).foregroundStyle(.secondary)
            if let retry { Button("重新加载", action: retry).font(.subheadline.weight(.semibold)) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let total = Int(seconds)
    return String(format: "%d:%02d", total / 60, total % 60)
}
