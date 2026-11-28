import SwiftUI

struct SongDetails: Identifiable {
    let song: Song
    let play: () -> Void
    var id: Int { song.id }
}

extension EnvironmentValues {
    @Entry var showSongDetails: (SongDetails) -> Void = { _ in }
}

struct SongDetailView: View {
    let details: SongDetails
    @Environment(MusicPlayer.self) private var player
    @Environment(MusicLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var album: AlbumDetail?
    @State private var loading = false
    @State private var showsDescription = false

    private var song: Song { details.song }
    private var tracks: [Song] { album?.songs?.isEmpty == false ? album!.songs! : [song] }
    private var title: String { album?.album.name ?? song.album?.name ?? song.name }
    private var artist: String {
        let name = album?.album.artistName ?? ""
        return name.isEmpty ? song.artistName : name
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    header
                    trackList.padding(.top, 22)
                    footer.padding(.top, 18)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("关闭")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .tint(Theme.accent)
        }
        .task(id: song.album?.id) { await load() }
    }

    private var header: some View {
        VStack(spacing: 0) {
            Artwork(url: secureArtworkURL(album?.album.picUrl) ?? song.artworkURL, asset: song.previewArtwork,
                    radius: 10, pixelSize: 960)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: sizeClass == .regular ? 300 : 270)
                .shadow(color: .black.opacity(0.18), radius: 20, y: 12)
                .padding(.top, 8)

            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .padding(.top, 20)
            Text(artist)
                .font(.title3)
                .foregroundStyle(Theme.accent)
                .multilineTextAlignment(.center)
                .padding(.top, 2)
            if let meta = metadata {
                Text(meta)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }

            HStack(spacing: 14) {
                actionButton("播放", systemImage: "play.fill") { play(tracks.first) }
                actionButton("随机播放", systemImage: "shuffle") { play(tracks.randomElement()) }
            }
            .padding(.top, 18)
            .disabled(tracks.allSatisfy { $0.id <= 0 })

            if let text = album?.album.description?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                Button { showsDescription = true } label: {
                    HStack(alignment: .lastTextBaseline) {
                        Text(text).lineLimit(3).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Text("更多").fontWeight(.semibold).foregroundStyle(.primary)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.top, 18)
                .sheet(isPresented: $showsDescription) {
                    NavigationStack {
                        ScrollView { Text(text).padding(20).frame(maxWidth: .infinity, alignment: .leading) }
                            .navigationTitle(title)
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar { Button("完成") { showsDescription = false } }
                    }
                    .presentationDetents([.medium, .large])
                }
            }
        }
    }

    private var metadata: String? {
        var parts: [String] = []
        if let type = album?.album.subType ?? album?.album.type, !type.isEmpty { parts.append(type) }
        if let date = album?.album.releaseDate { parts.append(date.formatted(.dateTime.year())) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func actionButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
    }

    private var trackList: some View {
        LazyVStack(spacing: 0) {
            Divider()
            if loading && album == nil {
                MusicLoadingIndicator().padding(.vertical, 24)
            }
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                Button { play(track) } label: {
                    HStack(spacing: 14) {
                        Group {
                            if player.song?.id == track.id {
                                Image(systemName: "waveform")
                                    .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
                                    .foregroundStyle(Theme.accent)
                            } else {
                                Text("\(index + 1)").foregroundStyle(.secondary)
                            }
                        }
                        .font(.body.monospacedDigit())
                        .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.name).lineLimit(1)
                            if track.artistName != artist, !track.artistName.isEmpty {
                                Text(track.artistName).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        if track.id == song.id && player.song?.id != track.id {
                            Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.accent)
                                .accessibilityLabel("当前歌曲")
                        }
                    }
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 38)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let date = album?.album.releaseDate {
                Text(date.formatted(.dateTime.year().month(.wide).day()))
            }
            let minutes = Int(tracks.reduce(0) { $0 + $1.duration } / 60)
            Text("\(tracks.count) 首歌曲，\(minutes) 分钟")
            if let company = album?.album.company, !company.isEmpty { Text("© \(company)") }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func play(_ track: Song?) {
        guard let track else { return }
        if track.id == song.id, player.song?.id == song.id {
            if !player.isPlaying { player.togglePlayback() }
        } else if track.id == song.id, album == nil {
            details.play()
        } else {
            player.play(track, queue: tracks, api: library.api)
        }
    }

    private func load() async {
        guard let id = song.album?.id, id > 0, let api = library.api else { return }
        loading = true
        album = try? await api.album(id: id)
        loading = false
    }
}
