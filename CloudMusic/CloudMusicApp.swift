import SwiftUI

@main
struct CloudMusicApp: App {
    @State private var library = MusicLibrary()
    @State private var player = MusicPlayer()
    @State private var watch = WatchBridge()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(player)
                .tint(Theme.accent)
                .task(id: library.connectionID) {
                    await library.refresh()
                }
                .task { watch.start(player: player, library: library) }
                .onChange(of: library.connectionID) {
                    player.reset()
                }
        }
    }
}
