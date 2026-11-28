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
                    if !loading && songs.isEmpty && error == nil {
                        ContentUnavailableView.search(text: query)
                    }
                    if songs.count < total && !songs.isEmpty && !loading {
                        Button("加载更多") { Task { await search(reset: false) } }
                            .frame(maxWidth: .infinity).padding()
                    }
                }
            }
            .padding(24).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
        .navigationTitle("搜索")
        .searchable(text: $query, prompt: "歌曲、歌手")
        .task(id: SearchKey(query: query, connection: library.connectionID)) {
            generation = UUID()
            songs = []
            total = 0
            error = nil
            loading = false
            guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            await search(reset: true)
        }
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

private struct SearchKey: Equatable { let query: String; let connection: UUID }
