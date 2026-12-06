import CryptoKit
import Foundation

/// Song search on services other than NetEase, using the same anonymous requests their websites make.
enum ExternalSearch {
    static func songs(_ keywords: String, source: MusicSource) async throws -> [Song] {
        switch source {
        case .netease: []
        case .kugou: try await kugou(keywords)
        case .qq: try await qq(keywords)
        }
    }

    private static func kugou(_ keywords: String) async throws -> [Song] {
        let now = String(Int(Date().timeIntervalSince1970 * 1000))
        let parameters = [
            "appid": "1014", "bitrate": "0", "clienttime": now, "clientver": "1000", "dfid": "-",
            "filter": "10", "inputtype": "0", "iscorrection": "1", "isfuzzy": "0", "keyword": keywords,
            "mid": now, "page": "1", "pagesize": "20", "platform": "WebFilter", "privilege_filter": "0",
            "srcappid": "2919", "token": "", "userid": "0", "uuid": now
        ]
        let secret = "NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt"
        let plain = secret + parameters.keys.sorted().map { "\($0)=\(parameters[$0]!)" }.joined() + secret
        let signature = Insecure.MD5.hash(data: Data(plain.utf8)).map { String(format: "%02x", $0) }.joined()
        var components = URLComponents(string: "https://complexsearch.kugou.com/v2/search/song")!
        components.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "signature", value: signature)]
        let response: KugouResponse = try await fetch(literalPlus(components), referer: "https://www.kugou.com/")
        return (response.data?.lists ?? []).compactMap { item in
            guard let key = item.FileHash, !key.isEmpty, let name = item.SongName else { return nil }
            return Song(source: .kugou, key: key, name: name,
                        artists: (item.SingerName ?? "").split(separator: "、").map(String.init),
                        album: item.AlbumName,
                        artwork: item.Image?.replacingOccurrences(of: "{size}", with: "240"),
                        duration: item.Duration ?? 0)
        }
    }

    /// QQ 音乐 only answers its suggestion endpoint without a login, so this returns a handful of songs.
    private static func qq(_ keywords: String) async throws -> [Song] {
        var components = URLComponents(string: "https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg")!
        components.queryItems = [URLQueryItem(name: "key", value: keywords), URLQueryItem(name: "format", value: "json")]
        let response: QQResponse = try await fetch(literalPlus(components), referer: "https://y.qq.com/")
        return (response.data?.song?.itemlist ?? []).compactMap { item in
            guard let key = item.mid, !key.isEmpty, let name = item.name else { return nil }
            return Song(source: .qq, key: key, name: name,
                        artists: (item.singer ?? "").split(separator: "/").map(String.init),
                        album: nil, artwork: nil, duration: 0)
        }
    }

    /// `URLComponents` leaves "+" as is, and servers read that as a space.
    private static func literalPlus(_ components: URLComponents) -> URL {
        var components = components
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    private static func fetch<T: Decodable>(_ url: URL, referer: String) async throws -> T {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue(referer, forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw MusicError.message("搜索服务暂时不可用。")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

private struct KugouResponse: Decodable {
    let data: Body?
    struct Body: Decodable { let lists: [Item]? }
    struct Item: Decodable {
        let FileHash: String?
        let SongName: String?
        let SingerName: String?
        let AlbumName: String?
        let Image: String?
        let Duration: Double?
    }
}

private struct QQResponse: Decodable {
    let data: Body?
    struct Body: Decodable { let song: Group? }
    struct Group: Decodable { let itemlist: [Item]? }
    struct Item: Decodable {
        let mid: String?
        let name: String?
        let singer: String?
    }
}
