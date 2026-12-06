import Foundation

/// Uses the embedded NetEase Swift SDK with an ephemeral transport.
actor NativeNetEase {
    private var activeCookie: String?
    private var activeClient: RequestClient?
    private var authorizationClient: RequestClient?

    func request(_ path: String, parameters: [String: String], cookie: String) async throws -> (Data, Int) {
        let client: RequestClient
        switch path {
        case "login/qr/key", "captcha/sent":
            client = makeClient(cookie: "")
            authorizationClient = client
        case "login/qr/check", "login/cellphone":
            client = authorizationClient ?? makeClient(cookie: "")
        default:
            client = activeClient(for: cookie)
        }
        let reply: APIResponse
        do {
            reply = try await perform(path, parameters, client: client)
        } catch let NCMError.apiError(code, body) {
            return (try JSONSerialization.data(withJSONObject: body), code)
        }
        var body = reply.body
        switch path {
        case "login/status", "login/qr/key":
            body = ["data": body, "code": body["code"] ?? 200]
        case "login/qr/check", "login/cellphone":
            if let token = client.sessionManager.cookies["MUSIC_U"], !token.isEmpty {
                body["cookie"] = ["MUSIC_U", "__csrf"].compactMap { name in
                    client.sessionManager.cookies[name].map { "\(name)=\($0)" }
                }.joined(separator: "; ")
                if authorizationClient === client { authorizationClient = nil }
            }
        default: break
        }
        return (try JSONSerialization.data(withJSONObject: body), reply.status)
    }

    private func activeClient(for cookie: String) -> RequestClient {
        if activeCookie == cookie, let activeClient { return activeClient }
        let client = makeClient(cookie: cookie)
        activeCookie = cookie
        activeClient = client
        return client
    }

    private func makeClient(cookie: String) -> RequestClient {
        let session = SessionManager(platformType: .iphone)
        session.updateCookies(from: cookie.split(separator: ";").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        })
        return RequestClient(session: APIClient.session, sessionManager: session)
    }

    private func perform(_ path: String, _ p: [String: String], client: RequestClient) async throws -> APIResponse {
        func value(_ key: String) throws -> String {
            guard let text = p[key], !text.isEmpty else { throw MusicError.message("缺少请求参数。") }
            return text
        }
        func integer(_ key: String, default fallback: Int? = nil) throws -> Int {
            guard let number = p[key].flatMap(Int.init) ?? fallback else {
                throw MusicError.message("缺少请求参数。")
            }
            return number
        }
        func send(_ endpoint: String, _ payload: [String: Any] = [:], _ mode: CryptoMode = .eapi) async throws -> APIResponse {
            try await client.request(uri: endpoint, data: payload, options: RequestOptions(crypto: mode))
        }

        switch path {
        case "personalized":
            return try await send("/api/personalized/playlist", [
                "limit": integer("limit", default: 24), "offset": 0, "total": true, "n": 1000
            ], .weapi)
        case "cloudsearch":
            return try await send("/api/cloudsearch/pc", [
                "s": value("keywords"), "type": 1, "limit": integer("limit", default: 40),
                "offset": integer("offset", default: 0), "total": true
            ])
        case "playlist/track/all":
            let detail = try await send("/api/v6/playlist/detail", ["id": integer("id"), "n": 100000, "s": 8])
            guard let playlist = detail.body["playlist"] as? [String: Any],
                  let ids = playlist["trackIds"] as? [[String: Any]] else { return detail }
            let offset = max(0, try integer("offset", default: 0))
            let limit = max(0, try integer("limit", default: 500))
            let page = ids.dropFirst(offset).prefix(limit).compactMap { $0["id"] as? Int }
            guard !page.isEmpty else { return APIResponse(status: 200, body: ["songs": []], cookies: []) }
            let tracks = page.map { ["id": $0] }
            let json = try JSONSerialization.data(withJSONObject: tracks)
            return try await send("/api/v3/song/detail", ["c": String(decoding: json, as: UTF8.self)])
        case "song/url/v1":
            let id = try integer("id")
            return try await send("/api/song/enhance/player/url/v1", [
                "ids": "[\(id)]", "level": p["level"] ?? "exhigh", "encodeType": "flac"
            ])
        case "lyric":
            return try await send("/api/song/lyric/v1", [
                "id": integer("id"), "cp": false, "tv": 0, "lv": 0, "rv": 0, "kv": 0, "yv": 0, "ytv": 0, "yrv": 0
            ])
        case "album":
            return try await send("/api/v1/album/\(try integer("id"))", [:], .weapi)
        case "login/status":
            return try await send("/api/w/nuser/account/get", [:], .weapi)
        case "login/qr/key":
            return try await send("/api/login/qrcode/unikey", ["type": 3])
        case "login/qr/create":
            var url = URLComponents()
            url.scheme = "https"
            url.host = "music.163.com"
            url.path = "/login"
            url.queryItems = [URLQueryItem(name: "codekey", value: try value("key"))]
            return APIResponse(status: 200, body: ["data": ["qrurl": url.string ?? ""]], cookies: [])
        case "login/qr/check":
            return try await send("/api/login/qrcode/client/login", ["key": value("key"), "type": 3])
        case "captcha/sent":
            return try await send("/api/sms/captcha/sent", [
                "ctcode": p["ctcode"] ?? "86", "cellphone": value("phone"), "secrete": "music_middleuser_pclogin"
            ], .weapi)
        case "login/cellphone":
            return try await send("/api/w/login/cellphone", [
                "type": "1", "https": "true", "remember": "true", "phone": value("phone"),
                "countrycode": p["countrycode"] ?? "86", "captcha": value("captcha")
            ], .weapi)
        case "user/playlist":
            return try await send("/api/user/playlist", [
                "uid": integer("uid"), "limit": integer("limit", default: 50),
                "offset": integer("offset", default: 0), "includeVideo": true
            ], .weapi)
        case "playlist/subscribe":
            let type = try integer("t")
            guard type == 1 || type == 2 else { throw MusicError.message("歌单收藏操作无效。") }
            let endpoint = type == 1 ? "/api/playlist/subscribe" : "/api/playlist/unsubscribe"
            return try await send(endpoint, ["id": integer("id")])
        case "likelist":
            return try await send("/api/song/like/get", ["uid": integer("uid")])
        case "like":
            return try await send("/api/radio/like", [
                "alg": "itembased", "trackId": integer("id"), "like": p["like"] == "true", "time": "3"
            ], .weapi)
        default:
            throw MusicError.message("网易云接口暂不可用。")
        }
    }
}
