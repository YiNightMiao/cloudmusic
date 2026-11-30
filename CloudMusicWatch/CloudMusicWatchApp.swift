import SwiftUI
import WatchConnectivity

@main
struct CloudMusicWatchApp: App {
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                NowPlayingPage()
                PlaylistsPage()
            }
            .tabViewStyle(.verticalPage)
            .environment(model)
        }
    }
}

struct WatchPlaylist: Identifiable, Hashable {
    let id: Int
    let name: String
}

@MainActor @Observable
final class WatchModel: NSObject, WCSessionDelegate {
    var title = ""
    var artist = ""
    var artwork: URL?
    var isPlaying = false
    var elapsed = 0.0
    var duration = 0.0
    var stamp = Date()
    var playlists: [WatchPlaylist] = []
    var reachable = false

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func progress(at date: Date) -> Double {
        min(duration, elapsed + (isPlaying ? max(0, date.timeIntervalSince(stamp)) : 0))
    }

    func send(_ command: String, id: Int? = nil) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        if command == "toggle" {
            elapsed = progress(at: .now)
            stamp = .now
            isPlaying.toggle()
        }
        var message: [String: Any] = ["command": command]
        if let id { message["id"] = id }
        session.sendMessage(message, replyHandler: nil)
    }

    private func apply(_ context: [String: Any], reachable: Bool) {
        self.reachable = reachable
        guard !context.isEmpty else { return }
        title = context["title"] as? String ?? ""
        artist = context["artist"] as? String ?? ""
        artwork = (context["artwork"] as? String).flatMap(URL.init(string:))
        isPlaying = context["isPlaying"] as? Bool ?? false
        elapsed = context["elapsed"] as? Double ?? 0
        duration = context["duration"] as? Double ?? 0
        stamp = Date(timeIntervalSince1970: context["stamp"] as? Double ?? Date().timeIntervalSince1970)
        playlists = (context["playlists"] as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["id"] as? Int, let name = item["name"] as? String else { return nil }
            return WatchPlaylist(id: id, name: name)
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        let context = session.receivedApplicationContext
        let reachable = session.isReachable
        Task { @MainActor in self.apply(context, reachable: reachable) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let reachable = session.isReachable
        Task { @MainActor in self.apply(applicationContext, reachable: reachable) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in self.reachable = reachable }
    }
}

struct NowPlayingPage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                AsyncImage(url: model.artwork) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "music.note")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.gray.opacity(0.3))
                }
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.title.isEmpty ? "未在播放" : model.title)
                        .font(.headline).lineLimit(1)
                    Text(model.artist.isEmpty ? "云间" : model.artist)
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ProgressView(value: model.duration > 0 ? model.progress(at: context.date) / model.duration : 0)
                    .tint(.white)
            }
            Spacer(minLength: 0)
            HStack {
                control("backward.fill", label: "上一首", size: 22) { model.send("previous") }
                Spacer(minLength: 0)
                control(model.isPlaying ? "pause.fill" : "play.fill", label: model.isPlaying ? "暂停" : "播放", size: 34) {
                    model.send("toggle")
                }
                Spacer(minLength: 0)
                control("forward.fill", label: "下一首", size: 22) { model.send("next") }
            }
            if !model.reachable {
                Text("在 iPhone 上打开云间").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
        .containerBackground(Color(red: 0.98, green: 0.18, blue: 0.33).gradient.opacity(0.45), for: .tabView)
    }

    private func control(_ symbol: String, label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 22, height: size + 22)
        }
        .buttonStyle(.plain)
        .disabled(!model.reachable)
        .accessibilityLabel(label)
    }
}

struct PlaylistsPage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        NavigationStack {
            List(model.playlists) { playlist in
                Button { model.send("playPlaylist", id: playlist.id) } label: {
                    Label(playlist.name, systemImage: "music.note.list").lineLimit(2)
                }
                .disabled(!model.reachable)
            }
            .overlay {
                if model.playlists.isEmpty {
                    ContentUnavailableView("没有歌单", systemImage: "music.note.list",
                                           description: Text("在 iPhone 上登录网易云"))
                }
            }
            .navigationTitle("歌单")
        }
    }
}
