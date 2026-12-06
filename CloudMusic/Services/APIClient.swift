import Foundation

enum MusicError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): text }
    }
}

struct APIClient: Sendable {
    var baseURL: URL? = nil
    var cookie: String = ""
    private let native = NativeNetEase()
    var credentialScope: String { baseURL?.absoluteString ?? "netease-direct" }

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 25
        return URLSession(configuration: configuration, delegate: SameOriginRedirects(), delegateQueue: nil)
    }()

    static func validatedURL(_ text: String) throws -> URL {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw MusicError.message("请输入完整的 API 服务地址，例如 https://music.example.com")
        }
        let local = host == "localhost" || host == "::1" || host == "[::1]"
            || host.hasSuffix(".local") || isPrivateIPv4(host)
        guard url.scheme?.lowercased() == "https" || local else {
            throw MusicError.message("公网 API 服务请使用 HTTPS，局域网服务可以使用 HTTP。")
        }
        return url
    }

    private static func isPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        return parts[0] == 10 || parts[0] == 127
            || (parts[0] == 192 && parts[1] == 168)
            || (parts[0] == 172 && (16...31).contains(parts[1]))
    }

    func request<T: Decodable>(_ path: String, parameters: [String: String] = [:]) async throws -> T {
        let result: (data: Data, status: Int)
        if let baseURL {
            result = try await gatewayRequest(path, parameters: parameters, baseURL: baseURL)
        } else {
            result = try await native.request(path, parameters: parameters, cookie: cookie)
        }
        try Task.checkCancellation()
        let envelope = try? JSONDecoder().decode(APIEnvelope.self, from: result.data)
        let code = envelope?.code ?? result.status
        if result.status == 401 || code == 301 {
            throw MusicError.message("登录已过期，请重新登录网易云账号。")
        }
        if code == -462 || code == 460 {
            if path == "playlist/subscribe", baseURL == nil {
                throw MusicError.message("网易云要求安全验证。")
            }
            throw MusicError.message("网易云要求安全验证，请稍后重试或试试另一种登录方式。")
        }
        if !(200...299).contains(result.status) || (code >= 400 && !(800...803).contains(code)) || code < 0 {
            throw MusicError.message(envelope?.errorMessage ?? "网易云请求失败（\(code)），请稍后重试。")
        }
        do {
            return try JSONDecoder().decode(T.self, from: result.data)
        } catch {
            throw MusicError.message("网易云返回的数据格式不兼容，请稍后重试。")
        }
    }

    private func gatewayRequest(_ path: String, parameters: [String: String], baseURL: URL) async throws -> (Data, Int) {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "timestamp", value: String(Int64(Date().timeIntervalSince1970 * 1000)))]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body = parameters
        if !cookie.isEmpty { body["cookie"] = cookie }
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MusicError.message("API 服务没有返回有效响应。")
        }
        return (data, http.statusCode)
    }

    func playlists() async throws -> [Playlist] {
        let response: PlaylistResponse = try await request("personalized", parameters: ["limit": "24"])
        return response.result ?? response.playlists ?? []
    }

    func personalPlaylists(userID: Int) async throws -> [Playlist] {
        try await UserPlaylistPage.load { offset in
            try await request("user/playlist", parameters: [
                "uid": String(userID), "limit": "50", "offset": String(offset)
            ])
        }
    }

    func setPlaylistCollected(_ collected: Bool, playlistID: Int) async throws {
        let response: APIEnvelope = try await request("playlist/subscribe", parameters: [
            "id": String(playlistID), "t": collected ? "1" : "2"
        ])
        guard response.code == 200 else {
            throw MusicError.message(response.errorMessage ?? "网易云未确认歌单收藏状态，请重试。")
        }
    }

    @MainActor
    func waitForQRConfirmation(
        key: String,
        waitUntilActive: () async throws -> Void,
        onProgress: (QRLoginProgress) -> Void
    ) async throws -> String? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(180))
        while true {
            try await waitUntilActive()
            try Task.checkCancellation()
            do {
                let check: QRCheckResponse = try await request("login/qr/check", parameters: [
                    "key": key, "noCookie": "true"
                ])
                switch check.code {
                case 800: return nil
                case 801: onProgress(.waitingForScan)
                case 802: onProgress(.waitingForApproval)
                case 803:
                    guard let cookie = check.cookie, !cookie.isEmpty else {
                        throw MusicError.message("未收到登录凭证，请刷新二维码。")
                    }
                    return cookie
                default: throw MusicError.message(check.message ?? "扫码登录暂时不可用，请稍后再试。")
                }
            } catch {
                try Task.checkCancellation()
                guard clock.now < deadline, Self.shouldRetryQRCheck(error) else { throw error }
                onProgress(.reconnecting)
            }
            if clock.now >= deadline { return nil }
            try await Task.sleep(for: .seconds(2))
        }
    }

    private static func shouldRetryQRCheck(_ error: Error) -> Bool {
        if case NCMError.networkError = error { return true }
        guard let urlError = error as? URLError else { return false }
        return [.networkConnectionLost, .notConnectedToInternet, .timedOut].contains(urlError.code)
    }

    func songs(playlistID: Int) async throws -> [Song] {
        var songs: [Song] = []
        let pageSize = 500
        while true {
            let response: SongResponse = try await request("playlist/track/all", parameters: [
                "id": String(playlistID), "limit": String(pageSize), "offset": String(songs.count)
            ])
            let page = response.songs ?? []
            if !page.isEmpty, let first = page.first, songs.contains(where: { $0.id == first.id }) {
                return songs
            }
            songs += page
            if page.count < pageSize { return songs }
        }
    }

    func search(_ keywords: String, offset: Int = 0) async throws -> SearchResult {
        let response: SearchResponse = try await request("cloudsearch", parameters: [
            "keywords": keywords, "type": "1", "limit": "40", "offset": String(offset)
        ])
        return response.result ?? SearchResult(songs: [], songCount: 0)
    }

    func streamURL(songID: Int) async throws -> URL {
        let response: StreamResponse = try await request("song/url/v1", parameters: [
            "id": String(songID), "level": "exhigh", "unblock": "false"
        ])
        guard let stream = response.data.first, let raw = stream.url, let url = secureArtworkURL(raw) else {
            if baseURL == nil && cookie.isEmpty {
                throw MusicError.message("网易云没有为游客提供这首歌的播放地址，请登录后重试。")
            }
            throw MusicError.message("这首歌暂时无法播放，请检查账号会员权益或歌曲所在地区的版权。")
        }
        if stream.freeTrialInfo != nil {
            throw MusicError.message("这首歌当前仅支持试听，请使用拥有完整播放权限的网易云账号。")
        }
        return url
    }

    func album(id: Int) async throws -> AlbumDetail {
        try await request("album", parameters: ["id": String(id)])
    }

    func lyrics(songID: Int, artistNames: [String] = []) async throws -> [LyricLine] {
        let response: LyricsResponse = try await request("lyric", parameters: ["id": String(songID)])
        return LyricParser.compose(lrc: response.lrc?.lyric ?? "", translation: response.tlyric?.lyric,
                                   words: response.yrc?.lyric, artistNames: artistNames)
    }
}

private final class SameOriginRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        guard let from = task.originalRequest?.url, let to = request.url,
              from.scheme == to.scheme, from.host == to.host,
              originPort(from) == originPort(to) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    private func originPort(_ url: URL) -> Int { url.port ?? (url.scheme == "https" ? 443 : 80) }
}

private struct APIEnvelope: Decodable {
    let code: Int?
    private let message: String?
    private let msg: String?
    var errorMessage: String? { message ?? msg }
}
struct PlaylistResponse: Decodable { let result: [Playlist]?; let playlists: [Playlist]? }
struct UserPlaylistPage: Decodable {
    let playlists: [Playlist]
    let more: Bool?

    private enum CodingKeys: String, CodingKey { case playlist, playlists, more }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        playlists = try values.decodeIfPresent([Playlist].self, forKey: .playlist)
            ?? values.decode([Playlist].self, forKey: .playlists)
        more = try values.decodeIfPresent(Bool.self, forKey: .more)
    }

    static func load(fetch: (Int) async throws -> Self) async throws -> [Playlist] {
        var offset = 0
        var result: [Playlist] = []
        var seen: Set<Int> = []
        while true {
            try Task.checkCancellation()
            let page = try await fetch(offset)
            let newLists = page.playlists.filter { seen.insert($0.id).inserted }
            result.append(contentsOf: newLists)
            if newLists.isEmpty || !(page.more ?? (page.playlists.count >= 50)) { return result }
            offset += page.playlists.count
        }
    }
}
struct SongResponse: Decodable { let songs: [Song]? }
struct SearchResult: Decodable, Sendable { let songs: [Song]?; let songCount: Int? }
struct SearchResponse: Decodable { let result: SearchResult? }
struct StreamResponse: Decodable {
    let data: [Stream]
    struct Stream: Decodable {
        let url: String?
        let freeTrialInfo: Trial?
        struct Trial: Decodable { let start: Double?; let end: Double? }
    }
}
struct AlbumDetail: Decodable, Sendable {
    let album: Info
    let songs: [Song]?

    struct Info: Decodable, Sendable {
        let id: Int?
        let name: String
        let picUrl: String?
        let publishTime: Double?
        let description: String?
        let company: String?
        let artist: Artist?
        let artists: [Artist]?
        let type: String?
        let subType: String?

        var artistName: String {
            let names = (artists?.isEmpty == false ? artists! : artist.map { [$0] } ?? []).map(\.name)
            return names.joined(separator: " / ")
        }
        var releaseDate: Date? { publishTime.map { Date(timeIntervalSince1970: $0 / 1000) } }
    }
}
struct LyricsResponse: Decodable {
    let lrc: Lyrics?
    let tlyric: Lyrics?
    let yrc: Lyrics?
    struct Lyrics: Decodable { let lyric: String? }
}
struct LoginStatusResponse: Decodable {
    let data: Status
    struct Status: Decodable { let profile: UserProfile? }
}
struct QRKeyResponse: Decodable {
    let data: Key
    struct Key: Decodable { let unikey: String }
}
struct QRCreateResponse: Decodable {
    let data: QR
    struct QR: Decodable { let qrurl: String }
}
struct QRCheckResponse: Decodable { let code: Int; let message: String?; let cookie: String? }
enum QRLoginProgress {
    case waitingForScan, waitingForApproval, reconnecting
}
