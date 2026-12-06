import CryptoKit
import Foundation

/// Search, streams and lyrics on services other than NetEase, using the requests their websites make.
/// `cookie` is the signed-in web session, or empty for an anonymous request.
enum ExternalMusic {
    static func songs(_ keywords: String, source: MusicSource, cookie: String) async throws -> [Song] {
        switch source {
        case .netease: []
        case .kugou: try await kugouSongs(keywords)
        case .qq: try await qqSongs(keywords, cookie: cookie)
        }
    }

    /// Throws when the service withholds the stream, which it does for most songs without a login.
    static func streamURL(for song: Song, cookie: String) async throws -> URL {
        guard let key = song.key else { throw unavailable(song.source) }
        switch song.source {
        case .netease:
            throw unavailable(.netease)
        case .kugou:
            guard let url = URL(string: try await kugouTrack(key, cookie: cookie).play_url ?? ""),
                  url.scheme?.hasPrefix("http") == true else { throw unavailable(.kugou) }
            return url
        case .qq:
            let session = Cookies(cookie)
            let uin = session.qqAccount
            let response: QQEnvelope<QQStreams> = try await qq([
                "module": "vkey.GetVkeyServer", "method": "CgiGetVkey",
                "param": ["guid": "10000", "songmid": [key], "songtype": [0], "uin": uin, "loginflag": 1,
                          "platform": "20"]
            ], cookie: cookie)
            guard let path = response.req.data?.midurlinfo?.first?.purl, !path.isEmpty,
                  let url = URL(string: "https://aqqmusic.tc.qq.com/" + path) else { throw unavailable(.qq) }
            return url
        }
    }

    static func lyrics(for song: Song, cookie: String) async throws -> [LyricLine] {
        guard let key = song.key else { return [] }
        let artists = song.artists.map(\.name)
        switch song.source {
        case .netease:
            return []
        case .kugou:
            return LyricParser.compose(lrc: try await kugouTrack(key, cookie: cookie).lyrics ?? "",
                                       translation: nil, words: nil, artistNames: artists)
        case .qq:
            let response: QQEnvelope<QQLyrics> = try await qq([
                "module": "music.musichallSong.PlayLyricInfo", "method": "GetPlayLyricInfo",
                "param": ["songMID": key, "crypt": 0, "qrc": 0, "trans": 1, "roma": 0]
            ], cookie: cookie)
            let text = { (encoded: String?) in
                Data(base64Encoded: encoded ?? "").flatMap { String(data: $0, encoding: .utf8) }
            }
            return LyricParser.compose(lrc: text(response.req.data?.lyric) ?? "",
                                       translation: text(response.req.data?.trans), words: nil, artistNames: artists)
        }
    }

    private static func unavailable(_ source: MusicSource) -> MusicError {
        .message("\(source.title)没有提供这首歌的播放地址。")
    }

    // MARK: 酷狗

    private static func kugou<T: Decodable>(_ address: String, _ extra: [String: String], cookie: String = "") async throws -> T {
        let session = Cookies(cookie)
        let now = String(Int(Date().timeIntervalSince1970 * 1000))
        let device = session["kg_mid"] ?? now
        var parameters = [
            "appid": "1014", "clienttime": now, "clientver": "20000", "dfid": session["kg_dfid"] ?? "-",
            "mid": device, "platid": "4", "srcappid": "2919", "token": session.kugouToken ?? "",
            "userid": session.kugouAccount ?? "0", "uuid": device
        ]
        parameters.merge(extra) { $1 }
        let secret = "NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt"
        let plain = secret + parameters.keys.sorted().map { "\($0)=\(parameters[$0]!)" }.joined() + secret
        let signature = Insecure.MD5.hash(data: Data(plain.utf8)).map { String(format: "%02x", $0) }.joined()
        var components = URLComponents(string: address)!
        components.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "signature", value: signature)]
        // `URLComponents` leaves "+" as is, and servers read that as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!, timeoutInterval: 12)
        request.setValue("https://www.kugou.com/", forHTTPHeaderField: "Referer")
        if !cookie.isEmpty { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
        return try await fetch(request)
    }

    private static func kugouSongs(_ keywords: String) async throws -> [Song] {
        let response: KugouSearch = try await kugou("https://complexsearch.kugou.com/v2/search/song", [
            "bitrate": "0", "filter": "10", "inputtype": "0", "iscorrection": "1", "isfuzzy": "0",
            "keyword": keywords, "page": "1", "pagesize": "20", "platform": "WebFilter", "privilege_filter": "0"
        ])
        return (response.data?.lists ?? []).compactMap { item in
            guard let key = item.EMixSongID, !key.isEmpty, let name = item.SongName else { return nil }
            return Song(source: .kugou, key: key, name: name,
                        artists: (item.SingerName ?? "").split(separator: "、").map(String.init),
                        album: item.AlbumName,
                        artwork: item.Image?.replacingOccurrences(of: "{size}", with: "240"),
                        duration: item.Duration ?? 0)
        }
    }

    private static func kugouTrack(_ key: String, cookie: String) async throws -> KugouTrack.Body {
        let response: KugouTrack = try await kugou("https://wwwapi.kugou.com/play/songinfo",
                                                   ["encode_album_audio_id": key], cookie: cookie)
        guard let track = response.data?.value else { throw unavailable(.kugou) }
        return track
    }

    // MARK: QQ 音乐

    /// The search only answers the desktop client; streams and lyrics answer the web player.
    private static func qq<T: Decodable>(_ call: [String: Any], cookie: String, desktop: Bool = false) async throws -> T {
        let session = Cookies(cookie)
        var common: [String: Any] = ["uin": session.qqAccount, "format": "json",
                                     "ct": desktop ? 19 : 24, "cv": desktop ? 1859 : 0]
        if let ticket = session.qqTicket { common["authst"] = ticket }
        var request = URLRequest(url: URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["comm": common, "req": call])
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        if !cookie.isEmpty { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
        return try await fetch(request)
    }

    private static func qqSongs(_ keywords: String, cookie: String) async throws -> [Song] {
        let full: QQEnvelope<QQSearch>? = try? await qq([
            "module": "music.search.SearchCgiService", "method": "DoSearchForQQMusicDesktop",
            "param": ["grp": 1, "num_per_page": 20, "page_num": 1, "query": keywords, "search_type": 0]
        ], cookie: cookie, desktop: true)
        let songs = (full?.req.data?.body?.song?.list ?? []).compactMap { item -> Song? in
            guard let key = item.mid, !key.isEmpty, let name = item.name else { return nil }
            let cover = item.album?.mid.flatMap { $0.isEmpty ? nil : "https://y.gtimg.cn/music/photo_new/T002R300x300M000\($0).jpg" }
            return Song(source: .qq, key: key, name: name, artists: (item.singer ?? []).compactMap(\.name),
                        album: item.album?.name, artwork: cover, duration: item.interval ?? 0)
        }
        if !songs.isEmpty { return songs }
        // The full search often answers 2001 (sign in first) to anonymous callers; suggestions always answer.
        var components = URLComponents(string: "https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg")!
        components.queryItems = [URLQueryItem(name: "key", value: keywords), URLQueryItem(name: "format", value: "json")]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!, timeoutInterval: 12)
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        let response: QQSuggestions = try await fetch(request)
        return (response.data?.song?.itemlist ?? []).compactMap { item in
            guard let key = item.mid, !key.isEmpty, let name = item.name else { return nil }
            return Song(source: .qq, key: key, name: name,
                        artists: (item.singer ?? "").split(separator: "/").map(String.init),
                        album: nil, artwork: nil, duration: 0)
        }
    }

    private static func fetch<T: Decodable>(_ request: URLRequest) async throws -> T {
        var request = request
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        // Sessions are passed explicitly, so shared cookies never leak between accounts.
        request.httpShouldHandleCookies = false
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw MusicError.message("音乐服务暂时不可用。")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// A `name=value; name=value` cookie header, and the fields each service signs in with.
struct Cookies {
    private let values: [String: String]

    init(_ header: String) {
        var values: [String: String] = [:]
        for pair in header.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 { values[parts[0]] = parts[1] }
        }
        self.values = values
    }

    subscript(name: String) -> String? { values[name].flatMap { $0.isEmpty ? nil : $0 } }

    /// QQ stores the account as `o0123456`; WeChat sign-ins use `wxuin` instead.
    var qqAccount: String {
        let raw = self["uin"] ?? self["wxuin"] ?? "0"
        let digits = raw.drop { !$0.isNumber }.drop { $0 == "0" }
        return digits.isEmpty ? "0" : String(digits)
    }
    var qqTicket: String? { self["qm_keyst"] ?? self["qqmusic_key"] }

    /// 酷狗 writes the session either as separate cookies or packed into one `KuGoo` cookie.
    private func kugou(_ name: String) -> String? {
        if let value = self[name] { return value }
        let packed = (self["KuGoo"] ?? "").removingPercentEncoding ?? ""
        for field in packed.split(separator: "&") {
            let parts = field.split(separator: "=", maxSplits: 1)
            if parts.count == 2, parts[0] == name { return String(parts[1]) }
        }
        return nil
    }
    var kugouAccount: String? { kugou("KugooID").flatMap { $0 == "0" ? nil : $0 } }
    var kugouToken: String? { kugou("t") }

    func isSignedIn(to source: MusicSource) -> Bool {
        switch source {
        case .netease: false
        case .kugou: kugouAccount != nil && kugouToken != nil
        case .qq: qqAccount != "0" && qqTicket != nil
        }
    }
}

private struct KugouSearch: Decodable {
    let data: Body?
    struct Body: Decodable { let lists: [Item]? }
    struct Item: Decodable {
        let EMixSongID: String?
        let SongName: String?
        let SingerName: String?
        let AlbumName: String?
        let Image: String?
        let Duration: Double?
    }
}

private struct KugouTrack: Decodable {
    let data: Lenient?
    struct Body: Decodable {
        let play_url: String?
        let lyrics: String?
    }
    /// On failure 酷狗 sends an empty array where the track object would be.
    struct Lenient: Decodable {
        let value: Body?
        init(from decoder: Decoder) throws { value = try? Body(from: decoder) }
    }
}

private struct QQEnvelope<Body: Decodable>: Decodable {
    let req: Reply
    struct Reply: Decodable { let data: Body? }
}

private struct QQStreams: Decodable {
    let midurlinfo: [Entry]?
    struct Entry: Decodable { let purl: String? }
}

private struct QQLyrics: Decodable {
    let lyric: String?
    let trans: String?
}

private struct QQSearch: Decodable {
    let body: Body?
    struct Body: Decodable { let song: Group? }
    struct Group: Decodable { let list: [Item]? }
    struct Item: Decodable {
        let mid: String?
        let name: String?
        let interval: Double?
        let singer: [Named]?
        let album: Named?
    }
    struct Named: Decodable {
        let mid: String?
        let name: String?
    }
}

private struct QQSuggestions: Decodable {
    let data: Body?
    struct Body: Decodable { let song: Group? }
    struct Group: Decodable { let itemlist: [Item]? }
    struct Item: Decodable {
        let mid: String?
        let name: String?
        let singer: String?
    }
}
