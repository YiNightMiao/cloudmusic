import Foundation
import Observation

@MainActor @Observable
final class MusicLibrary {
    private(set) var api: APIClient?
    private(set) var connectionID = UUID()
    private(set) var profile: UserProfile?
    private(set) var recommendations: [Playlist] = []
    private(set) var userPlaylists: [Playlist] = []
    private(set) var hasLoadedPersonalPlaylists = false
    private(set) var updatingPlaylistIDs: Set<Int> = []
    private(set) var likedIDs: Set<Int> = []
    private(set) var updatingLikes: Set<Int> = []
    private(set) var isLoading = false
    private(set) var isLoadingPersonalLibrary = false
    private(set) var personalLibraryError: String?
    @ObservationIgnored private var personalRefreshID = UUID()
    @ObservationIgnored private var playlistRevision = UUID()
    var error: String?
    var showSettings = false

    var isPreview: Bool { api == nil }
    var isDirect: Bool { api != nil && api?.baseURL == nil }
    var isLoggedIn: Bool { profile != nil }
    var serverAddress: String { api?.baseURL?.absoluteString ?? "" }
    var homePlaylists: [Playlist] { isPreview ? PreviewCatalog.playlists : recommendations }

    init() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "previewMode") { return }
        let url = defaults.string(forKey: "apiServer").flatMap { try? APIClient.validatedURL($0) }
        var client = APIClient(baseURL: url)
        client.cookie = KeychainStore.load(server: client.credentialScope)
        api = client
    }

    func connect(address: String) async throws {
        let url = try APIClient.validatedURL(address)
        let client = APIClient(baseURL: url, cookie: KeychainStore.load(server: url.absoluteString))
        let lists = try await client.playlists()
        UserDefaults.standard.set(url.absoluteString, forKey: "apiServer")
        UserDefaults.standard.removeObject(forKey: "previewMode")
        changeConnection(client, recommendations: lists)
    }

    func useDirectConnection() {
        UserDefaults.standard.removeObject(forKey: "apiServer")
        UserDefaults.standard.removeObject(forKey: "previewMode")
        var client = APIClient()
        client.cookie = KeychainStore.load(server: client.credentialScope)
        changeConnection(client)
    }

    private func changeConnection(_ client: APIClient?, recommendations: [Playlist] = []) {
        api = client
        profile = nil
        self.recommendations = recommendations
        resetPersonalPlaylists()
        likedIDs = []
        updatingLikes = []
        isLoading = false
        error = nil
        connectionID = UUID()
    }

    private func resetPersonalPlaylists() {
        userPlaylists = []
        hasLoadedPersonalPlaylists = false
        updatingPlaylistIDs = []
        isLoadingPersonalLibrary = false
        personalLibraryError = nil
        personalRefreshID = UUID()
    }

    func refresh() async {
        guard let api else { return }
        let generation = connectionID
        isLoading = true
        defer { if generation == connectionID { isLoading = false } }
        do {
            let lists = try await api.playlists()
            guard generation == connectionID else { return }
            recommendations = lists
            error = nil
        } catch is CancellationError { return }
        catch {
            guard generation == connectionID else { return }
            self.error = error.localizedDescription
        }
        guard !api.cookie.isEmpty else { return }
        do {
            let response: LoginStatusResponse = try await api.request("login/status")
            guard generation == connectionID, self.api?.cookie == api.cookie else { return }
            profile = response.data.profile
            if profile == nil {
                self.api?.cookie = ""
                KeychainStore.clear(server: api.credentialScope)
                resetPersonalPlaylists()
                likedIDs = []
                error = "登录已过期，请重新登录网易云账号。"
                return
            }
            await refreshPersonalLibrary()
        } catch is CancellationError { return }
        catch {
            guard generation == connectionID else { return }
            self.error = error.localizedDescription
        }
    }

    func authorize(cookie: String, connection: UUID) async throws {
        guard var client = api, connection == connectionID else { throw CancellationError() }
        client.cookie = cookie
        let result: LoginStatusResponse = try await client.request("login/status")
        guard let profile = result.data.profile else {
            throw MusicError.message("网易云尚未确认登录，请重新扫码。")
        }
        guard connection == connectionID else { throw CancellationError() }
        try KeychainStore.save(cookie, server: client.credentialScope)
        if self.profile?.userId != profile.userId || api?.cookie != cookie {
            resetPersonalPlaylists()
        }
        api = client
        self.profile = profile
        await refreshPersonalLibrary()
    }

    func refreshPersonalLibrary() async {
        guard let api, let profile else { return }
        let generation = connectionID
        let refreshID = UUID()
        personalRefreshID = refreshID
        isLoadingPersonalLibrary = true
        personalLibraryError = nil
        func isCurrent() -> Bool {
            generation == connectionID && personalRefreshID == refreshID
                && self.profile?.userId == profile.userId && self.api?.cookie == api.cookie
        }
        defer { if isCurrent() { isLoadingPersonalLibrary = false } }
        async let likes: LikeResponse = api.request("likelist", parameters: ["uid": String(profile.userId)])
        do {
            while isCurrent() {
                let revision = playlistRevision
                let playlists = try await api.personalPlaylists(userID: profile.userId)
                guard isCurrent() else { return }
                // A refresh that was already running may have missed a completed write.
                guard revision == playlistRevision else { continue }
                userPlaylists = playlists
                hasLoadedPersonalPlaylists = true
                break
            }
        } catch is CancellationError { return }
        catch {
            guard isCurrent() else { return }
            personalLibraryError = error.localizedDescription
        }
        if let response = try? await likes, isCurrent() {
            likedIDs = Set(response.ids)
        }
    }

    func ownsPlaylist(_ playlist: Playlist) -> Bool {
        guard let userID = profile?.userId else { return false }
        return playlist.userId == userID || userPlaylists.contains {
            $0.id == playlist.id && !$0.isCollected(by: userID)
        }
    }

    func isPlaylistCollected(_ playlist: Playlist) -> Bool {
        guard let userID = profile?.userId else { return false }
        return userPlaylists.contains { $0.id == playlist.id && $0.isCollected(by: userID) }
    }

    func togglePlaylistCollection(_ playlist: Playlist) async throws {
        guard playlist.id > 0 else { return }
        guard let api, let profile else { showSettings = true; return }
        guard !ownsPlaylist(playlist), updatingPlaylistIDs.insert(playlist.id).inserted else { return }
        let generation = connectionID
        func isCurrent() -> Bool {
            generation == connectionID && self.profile?.userId == profile.userId && self.api?.cookie == api.cookie
        }
        defer { if isCurrent() { updatingPlaylistIDs.remove(playlist.id) } }

        if !hasLoadedPersonalPlaylists { await refreshPersonalLibrary() }
        guard isCurrent() else { throw CancellationError() }
        guard hasLoadedPersonalPlaylists else {
            throw MusicError.message(personalLibraryError ?? "暂时无法确认收藏状态，请重试。")
        }
        guard !ownsPlaylist(playlist) else { return }

        let collected = !isPlaylistCollected(playlist)
        do {
            try await api.setPlaylistCollected(collected, playlistID: playlist.id)
        } catch {
            guard isCurrent() else { throw CancellationError() }
            throw error
        }
        guard isCurrent() else { throw CancellationError() }
        userPlaylists.removeAll { $0.id == playlist.id }
        if collected {
            var saved = playlist
            saved.subscribed = true
            userPlaylists.append(saved)
        }
        playlistRevision = UUID()
    }

    func toggleLike(_ song: Song) async {
        guard let api, isLoggedIn else { showSettings = true; return }
        guard !updatingLikes.contains(song.id) else { return }
        let generation = connectionID
        let shouldLike = !likedIDs.contains(song.id)
        updatingLikes.insert(song.id)
        defer { if generation == connectionID { updatingLikes.remove(song.id) } }
        do {
            let _: MutationResponse = try await api.request("like", parameters: [
                "id": String(song.id), "like": String(shouldLike)
            ])
            guard generation == connectionID else { return }
            if shouldLike { likedIDs.insert(song.id) } else { likedIDs.remove(song.id) }
        } catch {
            guard generation == connectionID else { return }
            self.error = error.localizedDescription
        }
    }

    func logout() {
        guard let api else { return }
        KeychainStore.clear(server: api.credentialScope)
        changeConnection(APIClient(baseURL: api.baseURL), recommendations: recommendations)
    }

    func showPreview() {
        UserDefaults.standard.set(true, forKey: "previewMode")
        changeConnection(nil)
    }
}

private struct LikeResponse: Decodable { let ids: [Int] }
private struct MutationResponse: Decodable { let code: Int }
