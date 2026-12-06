import SwiftUI

struct SearchView: View {
    @Environment(MusicLibrary.self) private var library
    @Environment(MusicPlayer.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var songs: [Song] = []
    @State private var total = 0
    @State private var loading = false
    @State private var error: String?
    @State private var generation = UUID()
    @State private var external: [MusicSource: [Song]] = [:]
    @State private var matching: Int?
    private var accounts: ExternalAccounts { .shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if library.isPreview {
                    ContentUnavailableView {
                        Label("找到你想听的", systemImage: "magnifyingglass")
                    } description: {
                        Text("连接网易云后即可搜索歌曲和歌手。")
                    } actions: {
                        Button("连接网易云") { library.useDirectConnection() }.buttonStyle(.borderedProminent)
                    }
                } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView("搜索你的下一首最爱", systemImage: "music.magnifyingglass", description: Text("输入歌曲名或歌手名"))
                } else {
                    if let error { ErrorNotice(message: error) { Task { await search(reset: true) } } }
                    LazyVStack(spacing: 0) {
                        ForEach(songs) { song in
                            SongRow(song: song, isCurrent: player.song?.id == song.id) {
                                player.play(song, queue: songs, api: library.api)
                            }
                            Divider().padding(.leading, 61)
                        }
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: songs.count)
                    if loading { MusicLoadingIndicator().frame(maxWidth: .infinity).padding() }
                    if !loading && songs.isEmpty && error == nil && external.values.allSatisfy(\.isEmpty) {
                        ContentUnavailableView.search(text: query)
                    }
                    if songs.count < total && !songs.isEmpty && !loading {
                        Button("加载更多") { Task { await search(reset: false) } }
                            .frame(maxWidth: .infinity).padding()
                    }
                    ForEach([MusicSource.kugou, .qq], id: \.self) { source in
                        if let found = external[source], !found.isEmpty {
                            SectionHeading(title: source.title, subtitle: accounts.isSignedIn(to: source)
                                ? "已登录，直接播放" : "未登录时只能直接播放部分歌曲，其余在网易云查找同一首歌")
                            LazyVStack(spacing: 0) {
                                ForEach(found) { song in
                                    SongRow(song: song, isCurrent: player.song?.id == song.id) {
                                        Task { await playExternal(song) }
                                    }
                                        .opacity(matching == song.id ? 0.5 : 1)
                                    Divider().padding(.leading, 61)
                                }
                            }
                        }
                    }
                }
            }
            .padding(24).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
        .navigationTitle("搜索")
        .searchable(text: $query, prompt: "搜索网易云、酷狗、QQ 音乐")
        .task(id: SearchKey(query: query, connection: library.connectionID, sessions: accounts.cookies)) {
            generation = UUID()
            songs = []
            external = [:]
            total = 0
            error = nil
            loading = false
            guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            async let others: Void = searchOtherServices()
            await search(reset: true)
            await others
        }
    }

    private func searchOtherServices() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = generation
        let session = accounts.cookies
        await withTaskGroup(of: (MusicSource, [Song]).self) { group in
            for source in [MusicSource.kugou, .qq] {
                group.addTask { (source, (try? await ExternalMusic.songs(term, source: source, cookie: session[source] ?? "")) ?? []) }
            }
            for await (source, found) in group where token == generation && !Task.isCancelled {
                external[source] = found
            }
        }
    }

    /// Plays from the song's own service, or the same song from NetEase when that service withholds it.
    private func playExternal(_ song: Song) async {
        guard let api = library.api, matching == nil else { return }
        matching = song.id
        defer { matching = nil }
        if let stream = try? await ExternalMusic.streamURL(for: song, cookie: accounts.cookie(for: song.source)) {
            player.play(song, queue: [song], api: api, stream: stream)
            return
        }
        do {
            let found = try await api.search("\(song.name) \(song.artists.first?.name ?? "")").songs ?? []
            let title = song.name.lowercased()
            // Compared without punctuation, because a credit split on "/" breaks names such as AC/DC apart.
            let letters = { (text: String) in text.lowercased().filter { $0.isLetter || $0.isNumber } }
            let credit = letters(song.artistName)
            guard let match = found.first(where: { candidate in
                candidate.name.lowercased() == title && (credit.isEmpty || candidate.artists.contains {
                    let name = letters($0.name)
                    return !name.isEmpty && credit.contains(name)
                })
            }) else {
                error = accounts.isSignedIn(to: song.source)
                    ? "\(song.source.title)没有提供「\(song.name)」的播放地址，网易云也没有找到这首歌。"
                    : "「\(song.name)」需要登录\(song.source.title)才能播放，可在设置里登录。"
                return
            }
            player.play(match, queue: [match], api: api)
        } catch is CancellationError { return }
        catch { self.error = error.localizedDescription }
    }

    private func search(reset: Bool) async {
        guard let api = library.api, !loading else { return }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        let token = generation
        loading = true
        error = nil
        defer { if token == generation { loading = false } }
        do {
            let result = try await api.search(term, offset: reset ? 0 : songs.count)
            guard token == generation, !Task.isCancelled else { return }
            let fetched = result.songs ?? []
            if reset { songs = fetched }
            else {
                let existing = Set(songs.map(\.id))
                songs += fetched.filter { !existing.contains($0.id) }
            }
            total = fetched.isEmpty ? songs.count : (result.songCount ?? songs.count)
        } catch is CancellationError { return }
        catch { if token == generation { self.error = error.localizedDescription } }
    }
}

private struct SearchKey: Equatable { let query: String; let connection: UUID; let sessions: [MusicSource: String] }
