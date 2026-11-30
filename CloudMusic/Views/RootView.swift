import SwiftUI

enum MusicTab: String, CaseIterable, Identifiable {
    case listen = "主页"
    case discover = "发现"
    case library = "资料库"
    case search = "搜索"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .listen: "house.fill"
        case .discover: "square.grid.2x2.fill"
        case .library: "music.note.house.fill"
        case .search: "magnifyingglass"
        }
    }
}

struct RootView: View {
    @Environment(MusicLibrary.self) private var library
    @Environment(MusicPlayer.self) private var player
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var playlistTransition
    @State private var selection: MusicTab = .listen
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var playerDrag = PlayerDrag()
    @State private var songDetails: SongDetails?

    private var settleAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.16) : .spring(duration: 0.5, bounce: 0)
    }

    var body: some View {
        @Bindable var library = library
        GeometryReader { geometry in
            let height = geometry.size.height
            Group {
                if sizeClass == .regular && geometry.size.width >= 760 {
                    NavigationSplitView(columnVisibility: $columns) {
                        MusicSidebar(selection: $selection)
                            .navigationSplitViewColumnWidth(min: 210, ideal: 235, max: 280)
                    } detail: {
                        content(for: selection, height: height).id(selection)
                    }
                    .navigationSplitViewStyle(.balanced)
                } else if #available(iOS 26.0, *) {
                    TabView(selection: $selection) {
                        ForEach([MusicTab.listen, .discover, .library]) { tab in
                            Tab(tab.rawValue, systemImage: tab.symbol, value: tab) {
                                content(for: tab, height: height, miniInset: false)
                            }
                        }
                        Tab(value: MusicTab.search, role: .search) {
                            content(for: .search, height: height, miniInset: false)
                        }
                    }
                    .tabBarMinimizeBehavior(.onScrollDown)
                    .tabViewBottomAccessory {
                        AccessoryMiniPlayer(onPull: { updatePull($0, opening: true, height: height) },
                                            onPullEnded: { endPull($0, opening: true, height: height) },
                                            onPullCancelled: cancelPull)
                    }
                } else {
                    TabView(selection: $selection) {
                        ForEach(MusicTab.allCases) { tab in
                            content(for: tab, height: height)
                                .tabItem { Label(tab.rawValue, systemImage: tab.symbol) }
                                .tag(tab)
                        }
                    }
                }
            }
            .modifier(PlayerUnderlayMotion())
            .background(Color.black.ignoresSafeArea())
            .allowsHitTesting(!player.isExpanded)
            .accessibilityHidden(player.isExpanded)
            .overlayPreferenceValue(MiniPlayerFrame.self) { frame in
                if let song = player.song {
                    PlayerPresentation(song: song, miniFrame: frame,
                                       onCollapse: { settle(expanded: false) },
                                       onPull: { updatePull($0, opening: false, height: height) },
                                       onPullEnded: { endPull($0, opening: false, height: height) },
                                       onPullCancelled: cancelPull)
                }
            }
        }
        .environment(playerDrag)
        .transaction(value: player.isExpanded) { transaction in
            if transaction.animation == nil { transaction.animation = settleAnimation }
        }
        .environment(\.showSongDetails) { songDetails = $0 }
        .onChange(of: player.song == nil) {
            if player.song == nil { playerDrag.progress = nil }
        }
        .sheet(isPresented: $library.showSettings) {
            SettingsView().presentationDetents([.large])
        }
        .sheet(item: $songDetails) { details in
            SongDetailView(details: details)
        }
    }

    private func content(for tab: MusicTab, height: CGFloat, miniInset: Bool = true) -> some View {
        let transition = PlaylistTransition(namespace: playlistTransition, tab: tab)
        return NavigationStack {
            Group {
                switch tab {
                case .listen: ListenView()
                case .discover: DiscoverView()
                case .library: LibraryView()
                case .search: SearchView()
                }
            }
            .environment(\.playlistTransition, transition)
            .navigationDestination(for: Playlist.self) { playlist in
                if reduceMotion {
                    PlaylistDetailView(playlist: playlist)
                } else {
                    // A zoomed destination covers the stack's own inset, so it carries its own mini player.
                    PlaylistDetailView(playlist: playlist)
                        .safeAreaInset(edge: .bottom, spacing: 6) {
                            miniPlayer(tab: tab, height: height, enabled: miniInset)
                        }
                        .navigationTransition(.zoom(sourceID: transition.sourceID(playlist), in: transition.namespace))
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { library.showSettings = true } label: {
                        AccountAvatar(url: secureArtworkURL(library.profile?.avatarUrl))
                    }
                    .accessibilityLabel("账号与连接设置")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 6) {
            miniPlayer(tab: tab, height: height, enabled: miniInset)
        }
    }

    @ViewBuilder
    private func miniPlayer(tab: MusicTab, height: CGFloat, enabled: Bool) -> some View {
        if enabled, player.song != nil {
            MiniPlayerView(tracksGeometry: tab == selection,
                           onPull: { updatePull($0, opening: true, height: height) },
                           onPullEnded: { endPull($0, opening: true, height: height) },
                           onPullCancelled: cancelPull)
                .padding(.horizontal, sizeClass == .compact ? 20 : 12)
        }
    }

    private func updatePull(_ value: DragGesture.Value, opening: Bool, height: CGFloat) {
        guard !reduceMotion else { return }
        let distance = value.translation.height * (opening ? -1 : 1)
        guard playerDrag.progress != nil || distance > abs(value.translation.width) * 1.15 else { return }
        let motion = min(max(distance / max(220, height * 0.9), 0), 1)
        playerDrag.progress = opening ? motion : 1 - motion
    }

    private func endPull(_ value: DragGesture.Value, opening: Bool, height: CGFloat) {
        let direction: CGFloat = opening ? -1 : 1
        let distance = value.translation.height * direction
        let projected = value.predictedEndTranslation.height * direction
        let threshold = min(155, height * 0.21)
        let commits = distance > abs(value.translation.width)
            && (distance > threshold || (distance > 20 && projected > threshold * 0.88))
        if let progress = playerDrag.progress, !reduceMotion {
            let expanded = commits ? opening : player.isExpanded
            let remaining = (progress - (expanded ? 1 : 0)) * max(220, height * 0.9)
            let direction: CGFloat = expanded ? -1 : 1
            let velocity = value.velocity.height * direction / max(abs(remaining), 56)
            let animation = Animation.interpolatingSpring(duration: commits ? 0.52 : 0.45, bounce: 0,
                                                          initialVelocity: min(max(velocity, -1.1), 2.6))
            settle(expanded: expanded, animation: animation)
        } else if commits {
            settle(expanded: opening)
        } else if opening,
                  abs(value.translation.width) > max(45, abs(value.translation.height) * 1.25) {
            if value.translation.width < 0 { player.next() }
            else { player.previous() }
        } else {
            cancelPull()
        }
    }

    private func cancelPull() {
        if playerDrag.progress != nil { settle(expanded: player.isExpanded) }
    }

    private func settle(expanded: Bool, animation: Animation? = nil) {
        withAnimation(animation ?? settleAnimation) {
            playerDrag.progress = nil
            player.isExpanded = expanded
        }
    }
}

private struct MusicSidebar: View {
    @Binding var selection: MusicTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var iconSize = 19.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                row(.listen, title: "主页", icon: "house")
                row(.discover, title: "发现", icon: "square.grid.2x2")
                row(.search, title: "搜索", icon: "magnifyingglass")

                Text("资料库")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.top, 18)
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
                row(.library, title: "所有歌单", icon: "music.note.list")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .background(Theme.secondary)
    }

    private func row(_ tab: MusicTab, title: LocalizedStringKey, icon: String) -> some View {
        let isSelected = selection == tab
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { selection = tab } label: {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: iconSize, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: iconSize * 1.25)
                    .accessibilityHidden(true)
                Text(title)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(isSelected ? Color(uiColor: .tertiarySystemFill) : .clear, in: shape)
            .contentShape(shape)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: isSelected)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct PlaylistTransition {
    let namespace: Namespace.ID
    let tab: MusicTab

    func sourceID(_ playlist: Playlist) -> String { "\(tab.rawValue)/\(playlist.id)" }
}

extension EnvironmentValues {
    @Entry var playlistTransition: PlaylistTransition?
}

struct PlaylistLink<Label: View>: View {
    let playlist: Playlist
    @ViewBuilder let label: () -> Label
    @Environment(\.playlistTransition) private var transition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationLink(value: playlist) {
            if let transition, !reduceMotion {
                label()
                    .matchedTransitionSource(id: transition.sourceID(playlist), in: transition.namespace) {
                        $0.clipShape(RoundedRectangle(cornerRadius: 10))
                    }
            } else {
                label()
            }
        }
        .buttonStyle(.plain)
    }
}
