import SwiftUI

@main
struct CloudMusicApp: App {
    @State private var library = MusicLibrary()
    @State private var player = MusicPlayer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(player)
                .tint(Theme.accent)
                .task(id: library.connectionID) {
                    await library.refresh()
                }
                .onChange(of: library.connectionID) {
                    player.reset()
                }
        }
    }
}
