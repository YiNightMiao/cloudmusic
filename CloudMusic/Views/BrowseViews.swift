import SwiftUI
import UIKit

struct ListenView: View {
    @Environment(MusicLibrary.self) private var library
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if sizeClass == .compact { PageHeader(title: "主页").padding(.horizontal, 20) }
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
                    .padding(.horizontal, margin)
                }
                if let error = library.error {
                    ErrorNotice(message: error) { Task { await library.refresh() } }
                        .padding(.horizontal, margin)
                }
                if library.isLoading && library.homePlaylists.isEmpty {
                    MusicLoadingIndicator(title: "正在载入").frame(maxWidth: .infinity).padding(60)
                }
                if !library.homePlaylists.isEmpty {
                    compactShelves
                } else if library.homePlaylists.isEmpty && !library.isLoading && library.error == nil {
                    ContentUnavailableView("暂时没有推荐", systemImage: "music.note", description: Text("稍后下拉刷新，发现更多音乐。"))
                }
            }
            .padding(.top, 6).padding(.bottom, 30)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("主页")
        .toolbar(sizeClass == .compact ? .hidden : .automatic, for: .navigationBar)
        .statusBarScrim(sizeClass == .compact)
        .refreshable { await library.refresh() }
    }

    private var margin: CGFloat { sizeClass == .compact ? 20 : 24 }

    private var compactShelves: some View {
        let picks = Array(library.homePlaylists.prefix(6))
        let more = Array(library.homePlaylists.dropFirst(6).prefix(12))
        return VStack(alignment: .leading, spacing: 28) {
            shelf(library.isPreview ? "预览歌单" : "为你精选") {
                ForEach(picks) { playlist in
                    PlaylistLink(playlist: playlist) { pickCard(playlist) }
                }
            }
            if !more.isEmpty {
                shelf("更多推荐") {
                    ForEach(more) { playlist in
                        PlaylistLink(playlist: playlist) {
                            PlaylistCard(playlist: playlist).frame(width: sizeClass == .compact ? 160 : 190)
                        }
                    }
                }
            }
        }
    }

    private func shelf<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                Text(title).font(.title2.bold())
                Image(systemName: "chevron.right").font(.headline.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, margin)
            .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) { content() }
                    .scrollTargetLayout()
            }
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }

    private func pickCard(_ playlist: Playlist) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack(alignment: .bottomLeading) {
            Artwork(url: playlist.artworkURL, asset: playlist.previewArtwork, radius: 0)
                .frame(width: 336, height: 336)
                .frame(width: 252, height: 336)
                .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.25), .black.opacity(0.82)],
                           startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(playlist.description ?? "网易云音乐").font(.caption).lineLimit(2).opacity(0.78)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.white)
            .padding(14)
        }
        .frame(width: 252, height: 336)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.08)))
        .accessibilityElement(children: .combine)
    }
}

struct DiscoverView: View {
    @Environment(MusicLibrary.self) private var library
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if sizeClass == .compact { PageHeader(title: "发现") }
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
            .padding(.horizontal, sizeClass == .compact ? 20 : 24).padding(.vertical, sizeClass == .compact ? 6 : 24)
            .frame(maxWidth: 1400).frame(maxWidth: .infinity)
        }
        .navigationTitle("发现")
        .toolbar(sizeClass == .compact ? .hidden : .automatic, for: .navigationBar)
        .statusBarScrim(sizeClass == .compact)
        .refreshable { await library.refresh() }
    }
}

struct LibraryCategory: Hashable {
    let title: String
    let saved: Bool
}

struct LibraryView: View {
    @Environment(MusicLibrary.self) private var library
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            if let profile = library.profile {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if sizeClass == .compact { PageHeader(title: "资料库") }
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
                            if sizeClass == .compact {
                                VStack(spacing: 0) {
                                    libraryRow("创建的歌单", icon: "music.note.list", saved: false)
                                    libraryRow("收藏的歌单", icon: "star.square.on.square", saved: true)
                                }
                                playlistSection("所有歌单", playlists: library.userPlaylists)
                            } else {
                                playlistSection("创建的歌单", playlists: created)
                                playlistSection("收藏的歌单", playlists: saved)
                            }
                        }
                    }
                    .padding(.horizontal, sizeClass == .compact ? 20 : 24)
                    .padding(.vertical, sizeClass == .compact ? 6 : 24)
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
        .navigationDestination(for: LibraryCategory.self) { categoryView($0) }
        .navigationTitle("资料库")
        .toolbar(sizeClass == .compact && library.profile != nil ? .hidden : .automatic, for: .navigationBar)
        .statusBarScrim(sizeClass == .compact && library.profile != nil)
    }

    private func categoryView(_ category: LibraryCategory) -> some View {
        let userID = library.profile?.userId
        let playlists = library.userPlaylists.filter { playlist in
            userID.map { playlist.isCollected(by: $0) == category.saved } ?? false
        }
        return ScrollView { playlistGrid(playlists).padding(20) }
            .navigationTitle(category.title)
    }

    private func libraryRow(_ title: String, icon: String, saved: Bool) -> some View {
        NavigationLink(value: LibraryCategory(title: title, saved: saved)) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                Text(title).font(.title3)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Divider().padding(.leading, 48) }
    }

    @ViewBuilder
    private func playlistSection(_ title: String, playlists: [Playlist]) -> some View {
        if !playlists.isEmpty {
            SectionHeading(title: title)
            playlistGrid(playlists)
        }
    }

    private func playlistGrid(_ playlists: [Playlist]) -> some View {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 240), spacing: 20)], spacing: 26) {
                ForEach(playlists) { playlist in
                    PlaylistLink(playlist: playlist) { PlaylistCard(playlist: playlist) }
                }
            }
    }
}

struct PlaylistDetailView: View {
    let playlist: Playlist
    @Environment(MusicLibrary.self) private var library
    @Environment(MusicPlayer.self) private var player
    @Environment(\.scenePhase) private var scenePhase
    @State private var songs: [Song] = []
    @State private var loading = true
    @State private var error: String?
    @State private var collectionError: String?
    @State private var collectionHandoffConnection: UUID?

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
        .refreshable { await library.refreshPersonalLibrary() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, let connection = collectionHandoffConnection else { return }
            collectionHandoffConnection = nil
            guard connection == library.connectionID else { return }
            Task { await library.refreshPersonalLibrary() }
        }
        .alert("收藏操作失败", isPresented: Binding(
            get: { collectionError != nil },
            set: { if !$0 { collectionError = nil } }
        ), presenting: collectionError) { _ in
            if library.isDirect && library.isLoggedIn {
                Button("前往网易云音乐") { Task { await openNetEasePlaylist() } }
            }
            Button("好", role: .cancel) { collectionError = nil }
        } message: { message in
            if library.isDirect && library.isLoggedIn {
                Text("\(message)\n\n请在网易云音乐使用同一账号完成收藏或取消收藏。返回云间后也可下拉刷新。")
            } else {
                Text(message)
            }
        }
    }

    private func openNetEasePlaylist() async {
        guard let appLink = URL(string: "https://m.music.163.com/m/applink/?scheme=orpheus%3A%2F%2Fplaylist%2F\(playlist.id)"),
              let webURL = URL(string: "https://music.163.com/playlist?id=\(playlist.id)") else { return }
        let connection = library.connectionID
        collectionHandoffConnection = connection
        if await UIApplication.shared.open(appLink, options: [.universalLinksOnly: true]) { return }
        guard connection == library.connectionID else { return }
        if !(await UIApplication.shared.open(webURL)), collectionHandoffConnection == connection {
            collectionHandoffConnection = nil
            collectionError = "无法打开网易云音乐歌单，请重试。"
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
