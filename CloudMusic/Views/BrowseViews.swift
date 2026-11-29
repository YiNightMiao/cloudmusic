import SwiftUI

struct ListenView: View {
    @Environment(MusicLibrary.self) private var library

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if library.isPreview {
                    Button { library.showSettings = true } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "icloud")
                            Text("连接网易云，听你的音乐").font(.subheadline.weight(.medium))
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                        .padding(14).background(Theme.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                if let error = library.error {
                    ErrorNotice(message: error) { Task { await library.refresh() } }
                }
                if library.isLoading && library.homePlaylists.isEmpty {
                    MusicLoadingIndicator(title: "正在载入").frame(maxWidth: .infinity).padding(60)
                }
                if let first = library.homePlaylists.first {
                    PlaylistLink(playlist: first) { hero(first) }
                }
                if !library.homePlaylists.isEmpty {
                    SectionHeading(title: library.isPreview ? "预览歌单" : "为你精选")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 235), spacing: 18)], alignment: .leading, spacing: 25) {
                        ForEach(library.homePlaylists.dropFirst().prefix(12)) { playlist in
                            PlaylistLink(playlist: playlist) { PlaylistCard(playlist: playlist) }
                        }
                    }
                } else if !library.isLoading && library.error == nil {
                    ContentUnavailableView("暂时没有推荐", systemImage: "music.note", description: Text("稍后下拉刷新，发现更多音乐。"))
                }
            }
            .padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 30)
            .frame(maxWidth: 1400)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("现在就听")
        .refreshable { await library.refresh() }
    }

    private func hero(_ playlist: Playlist) -> some View {
        ZStack(alignment: .bottomLeading) {
            Artwork(url: playlist.artworkURL, asset: playlist.previewArtwork, radius: 18)
            LinearGradient(colors: [.clear, .black.opacity(0.15), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                Text(playlist.name).font(.system(.largeTitle, design: .rounded, weight: .bold)).lineLimit(2)
                HStack(alignment: .bottom, spacing: 18) {
                    Text(playlist.description ?? "听见此刻的好音乐")
                        .font(.subheadline).lineLimit(2).opacity(0.9)
                    Spacer(minLength: 8)
                    Image(systemName: "play.fill")
                        .font(.title3).frame(width: 48, height: 48)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
            .foregroundStyle(.white).padding(26)
        }
        .frame(height: 340)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

struct DiscoverView: View {
    @Environment(MusicLibrary.self) private var library

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if library.isPreview {
                    Text("界面预览 · 连接网易云后浏览真实歌单")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if let error = library.error { ErrorNotice(message: error) { Task { await library.refresh() } } }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 260), spacing: 20)], spacing: 28) {
                    ForEach(library.homePlaylists) { playlist in
                        PlaylistLink(playlist: playlist) { PlaylistCard(playlist: playlist) }
                    }
                }
                if library.isLoading { MusicLoadingIndicator().frame(maxWidth: .infinity) }
            }
            .padding(24).frame(maxWidth: 1400).frame(maxWidth: .infinity)
        }
        .navigationTitle("发现")
        .refreshable { await library.refresh() }
    }
}

struct LibraryView: View {
    @Environment(MusicLibrary.self) private var library

    var body: some View {
        Group {
            if let profile = library.profile {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if let error = library.personalLibraryError {
                            ErrorNotice(message: error) { Task { await library.refreshPersonalLibrary() } }
                        }
                        if library.userPlaylists.isEmpty {
                            if library.isLoadingPersonalLibrary {
                                MusicLoadingIndicator(title: "正在同步歌单").frame(maxWidth: .infinity).padding(32)
                            } else if library.personalLibraryError == nil {
                                ContentUnavailableView("没有找到歌单", systemImage: "music.note.list")
                            }
                        } else {
                            let saved = library.userPlaylists.filter { $0.isCollected(by: profile.userId) }
                            let created = library.userPlaylists.filter { !$0.isCollected(by: profile.userId) }
                            playlistSection("创建的歌单", playlists: created)
                            playlistSection("收藏的歌单", playlists: saved)
                        }
                    }.padding(24)
                }
                .refreshable { await library.refreshPersonalLibrary() }
            } else {
                ContentUnavailableView {
                    Label("你的音乐，都在这里", systemImage: "music.note.house")
                } description: {
                    Text("登录网易云账号，同步你收藏的歌单与喜欢的歌曲。")
                } actions: {
                    Button("连接网易云音乐") { library.showSettings = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("资料库")
    }

    @ViewBuilder
    private func playlistSection(_ title: String, playlists: [Playlist]) -> some View {
        if !playlists.isEmpty {
            SectionHeading(title: title)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 240), spacing: 20)], spacing: 26) {
                ForEach(playlists) { playlist in
                    PlaylistLink(playlist: playlist) { PlaylistCard(playlist: playlist) }
                }
            }
        }
    }
}

struct PlaylistDetailView: View {
    let playlist: Playlist
    @Environment(MusicLibrary.self) private var library
    @Environment(MusicPlayer.self) private var player
    @State private var songs: [Song] = []
    @State private var loading = true
    @State private var error: String?
    @State private var collectionError: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom, spacing: 30) {
                        cover.frame(width: 260, height: 260)
                        description.frame(minWidth: 260, maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(spacing: 22) {
                        cover.frame(width: 240, height: 240)
                        description
                    }
                }
                if let error { ErrorNotice(message: error) { Task { await load() } } }
                if loading { MusicLoadingIndicator(title: "正在载入").padding(30) }
                LazyVStack(spacing: 0) {
                    ForEach(songs) { song in
                        SongRow(song: song, isCurrent: player.song?.id == song.id) {
                            player.play(song, queue: songs, api: library.api)
                        }
                        Divider().padding(.leading, 61)
                    }
                }
                if !loading && songs.isEmpty && error == nil {
                    ContentUnavailableView("歌单中还没有歌曲", systemImage: "music.note.list")
                }
            }
            .padding(24).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: library.connectionID) { await load() }
        .alert("收藏操作失败", isPresented: Binding(
            get: { collectionError != nil },
            set: { if !$0 { collectionError = nil } }
        )) {
            Button("好", role: .cancel) { collectionError = nil }
        } message: {
            Text(collectionError ?? "")
        }
    }

    private var cover: some View {
        Artwork(url: playlist.artworkURL, asset: playlist.previewArtwork, radius: 16)
            .shadow(color: .black.opacity(0.13), radius: 18, y: 10)
    }

    private var description: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(playlist.name).font(.title.bold())
            Text(playlist.id < 0 ? "云间 · 界面预览" : "网易云音乐").font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent)
            if let text = playlist.description, !text.isEmpty {
                Text(text).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
            }
            HStack(spacing: 12) {
                Button {
                    if let song = songs.first { player.play(song, queue: songs, api: library.api) }
                } label: {
                    Label(playlist.id < 0 ? "预览播放器" : "播放", systemImage: "play.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 7)
                }
                .buttonStyle(.borderedProminent).disabled(songs.isEmpty)
                if playlist.id > 0 && !library.ownsPlaylist(playlist) {
                    collectionButton
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var collectionButton: some View {
        let collected = library.isPlaylistCollected(playlist)
        let updating = library.updatingPlaylistIDs.contains(playlist.id)
        return Button {
            Task {
                do { try await library.togglePlaylistCollection(playlist) }
                catch is CancellationError { return }
                catch { collectionError = error.localizedDescription }
            }
        } label: {
            ZStack {
                Label(collected ? "已收藏" : "收藏", systemImage: collected ? "checkmark" : "plus")
                    .opacity(updating ? 0 : 1)
                if updating { ProgressView().controlSize(.small) }
            }
            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 7)
        }
        .buttonStyle(.bordered)
        .disabled(updating || (library.isLoadingPersonalLibrary && !library.hasLoadedPersonalPlaylists))
        .accessibilityLabel(collected ? "取消收藏歌单" : "收藏歌单")
        .accessibilityAddTraits(collected ? .isSelected : [])
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        if playlist.id < 0 { songs = PreviewCatalog.songs; return }
        guard let api = library.api else { return }
        do { songs = try await api.songs(playlistID: playlist.id) }
        catch is CancellationError { return }
        catch { self.error = error.localizedDescription }
    }
}
