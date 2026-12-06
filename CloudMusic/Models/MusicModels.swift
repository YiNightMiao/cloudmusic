import Foundation

struct Artist: Codable, Hashable, Sendable {
    let id: Int?
    let name: String
}

struct Album: Codable, Hashable, Sendable {
    let id: Int?
    let name: String?
    let picUrl: String?
}

enum MusicSource: String, CaseIterable, Hashable, Identifiable, Sendable {
    case netease, kugou, qq

    var id: String { rawValue }

    var title: String {
        switch self {
        case .netease: "网易云音乐"
        case .kugou: "酷狗音乐"
        case .qq: "QQ 音乐"
        }
    }
}

struct Song: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let artists: [Artist]
    let album: Album?
    let duration: Double
    var previewArtwork: String? = nil
    var source = MusicSource.netease
    /// The song's identifier on its own service, for songs that are not from NetEase.
    var key: String? = nil

    var artistName: String { artists.map(\.name).joined(separator: " / ") }
    var artworkURL: URL? { secureArtworkURL(album?.picUrl) }

    enum CodingKeys: String, CodingKey {
        case id, name, ar, artists, al, album, dt, duration
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(Int.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        artists = try values.decodeIfPresent([Artist].self, forKey: .ar)
            ?? values.decodeIfPresent([Artist].self, forKey: .artists) ?? []
        album = try values.decodeIfPresent(Album.self, forKey: .al)
            ?? values.decodeIfPresent(Album.self, forKey: .album)
        duration = (try values.decodeIfPresent(Double.self, forKey: .dt)
            ?? values.decodeIfPresent(Double.self, forKey: .duration) ?? 0) / 1000
    }

    /// A search result from another service. `key` is that service's own song identifier.
    init(source: MusicSource, key: String, name: String, artists: [String], album: String?,
         artwork: String?, duration: Double) {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in "\(source.rawValue):\(key)".utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        // Above every NetEase song ID, so results from different services never collide.
        id = Int(hash >> 4) | (1 << 60)
        self.name = name
        self.artists = artists.map { Artist(id: nil, name: $0) }
        self.album = Album(id: nil, name: album, picUrl: artwork)
        self.duration = duration
        self.source = source
        self.key = key
    }

    init(id: Int, name: String, artist: String, album: String, artwork: String) {
        self.id = id
        self.name = name
        artists = [Artist(id: nil, name: artist)]
        self.album = Album(id: nil, name: album, picUrl: nil)
        duration = 36
        previewArtwork = artwork
    }
}

struct Playlist: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let coverImgUrl: String?
    let picUrl: String?
    let description: String?
    let trackCount: Int?
    let playCount: Double?
    var userId: Int?
    var subscribed: Bool?
    var previewArtwork: String? = nil

    var artworkURL: URL? { secureArtworkURL(coverImgUrl ?? picUrl) }

    func isCollected(by userID: Int) -> Bool {
        if let userId { return userId != userID }
        return subscribed == true
    }

    init(id: Int, name: String, artwork: String, description: String) {
        self.id = id
        self.name = name
        coverImgUrl = nil
        picUrl = nil
        self.description = description
        trackCount = nil
        playCount = nil
        previewArtwork = artwork
    }
}

struct UserProfile: Decodable, Sendable {
    let userId: Int
    let nickname: String
    let avatarUrl: String?
}

struct LyricWord: Hashable, Sendable {
    let start: Double
    let duration: Double
    let text: String

    func progress(at time: Double) -> Double {
        guard time >= start else { return 0 }
        guard duration > 0 else { return 1 }
        return min((time - start) / duration, 1)
    }
}

enum LyricVocalPart: Equatable, Sendable {
    case first, second, together
}

struct LyricLine: Identifiable, Equatable, Sendable {
    let time: Double
    let text: String
    var translation: String? = nil
    var words: [LyricWord] = []
    var vocalPart: LyricVocalPart? = nil
    var id: Double { time }

    func karaokeSegments(estimatedDuration: Double) -> [LyricWord] {
        guard words.isEmpty else { return words }
        let breaks: Set<Character> = ["，", "。", "、", "？", "！", "；", ",", ".", "?", "!", ";", "…", "—"]
        var phrases: [String] = []
        var phrase = ""
        var endsPhrase = false
        for character in text {
            let pause = breaks.contains(character) || character.isNewline
            if endsPhrase && !pause && !character.isWhitespace {
                phrases.append(phrase)
                phrase = ""
                endsPhrase = false
            }
            phrase.append(character)
            endsPhrase = endsPhrase || pause
        }
        if !phrase.isEmpty { phrases.append(phrase) }
        let pauses = max(0, phrases.count - 1)
        let pauseLength = min(0.28, estimatedDuration * 0.24 / Double(max(1, pauses)))
        let sungDuration = estimatedDuration - Double(pauses) * pauseLength
        let total = Double(max(1, text.count))
        var start = time
        return phrases.map { phrase in
            let duration = sungDuration * Double(phrase.count) / total
            defer { start += duration + pauseLength }
            return LyricWord(start: start, duration: duration, text: phrase)
        }
    }

    func sungCharacters(at time: Double) -> Double {
        var count = 0.0
        for word in words {
            let length = Double(word.text.count)
            if time >= word.start + word.duration {
                count += length
            } else {
                if time > word.start { count += length * (time - word.start) / max(word.duration, 0.01) }
                break
            }
        }
        return count
    }

    static func activeIndex(in lines: [Self], at time: Double) -> Int? {
        // The media clock may round a seek to a nearby audio sample.
        let position = time + 0.0005
        var lower = 0
        var upper = lines.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if lines[middle].time <= position { lower = middle + 1 }
            else { upper = middle }
        }
        return lower > 0 ? lower - 1 : nil
    }
}

enum LyricParser {
    static func compose(lrc: String, translation: String?, words: String?, artistNames: [String] = []) -> [LyricLine] {
        var lines = parseWords(words ?? "")
        let duet = Duet(artistNames: artistNames)
        if let duet {
            let plain = duet.tagged(parse(lrc))
            let timed = duet.tagged(lines)
            lines = timed.isEmpty ? plain.map(\.lyric) : duet.reconciled(timed, with: plain)
        } else if lines.isEmpty {
            lines = parse(lrc)
        }
        guard !lines.isEmpty else { return [] }
        let translationLines = parse(translation ?? "")
        let translated = (duet?.tagged(translationLines).map(\.lyric) ?? translationLines).filter {
            let text = $0.text.trimmingCharacters(in: .whitespaces)
            return !text.isEmpty && text != "//"
        }
        guard !translated.isEmpty else { return lines }
        var gaps = [Double](repeating: .infinity, count: lines.count)
        var next = 0
        for line in translated {
            while next + 1 < lines.count,
                  abs(lines[next + 1].time - line.time) <= abs(lines[next].time - line.time) {
                next += 1
            }
            let gap = abs(lines[next].time - line.time)
            if gap < 0.6, gap < gaps[next] {
                gaps[next] = gap
                lines[next].translation = line.text
            }
        }
        return lines
    }

    private struct Duet {
        struct Cue {
            let part: LyricVocalPart
            let time: Double
            let index: Int
        }

        struct TaggedLine {
            let lyric: LyricLine
            let cue: Cue?
        }

        let first: String
        let second: String

        init?(artistNames: [String]) {
            let names = artistNames.map(Self.normalized)
            guard names.count == 2, !names[0].isEmpty, !names[1].isEmpty, names[0] != names[1] else { return nil }
            first = names[0]
            second = names[1]
        }

        static func normalized(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }

        func tagged(_ lines: [LyricLine]) -> [TaggedLine] {
            var activeCue: Cue?
            var pendingCue: Cue?
            var cueIndex = 0
            return lines.compactMap { line in
                let sections = line.text.split(separator: "\n", omittingEmptySubsequences: false)
                var sung: [Substring] = []
                var rowCue: Cue?
                for section in sections {
                    if let next = cue(String(section)) {
                        cueIndex += 1
                        pendingCue = Cue(part: next, time: line.time, index: cueIndex)
                    } else {
                        if sung.isEmpty {
                            rowCue = pendingCue
                            pendingCue = nil
                        }
                        sung.append(section)
                    }
                }
                guard !sung.isEmpty else { return nil }
                var row = sung.count == sections.count ? line : LyricLine(time: line.time, text: sung.joined(separator: "\n"))
                if let rowCue { activeCue = rowCue }
                row.vocalPart = activeCue?.part
                return TaggedLine(lyric: row, cue: activeCue)
            }
        }

        func reconciled(_ timed: [TaggedLine], with plain: [TaggedLine]) -> [LyricLine] {
            guard plain.contains(where: { $0.cue != nil }) else { return timed.map(\.lyric) }
            let matchTolerance = 1.0
            let byText = Dictionary(grouping: plain) { Self.normalized($0.lyric.text) }
            let timedText = timed.map { Self.normalized($0.lyric.text) }
            let timedCounts = timedText.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
            // A line that occurs once in both tracks can align nearby handoffs across the two clocks.
            let anchors = zip(timed, timedText).compactMap { row, text -> (time: Double, offset: Double)? in
                guard timedCounts[text] == 1, let matches = byText[text], matches.count == 1 else { return nil }
                let offset = matches[0].lyric.time - row.lyric.time
                return abs(offset) < matchTolerance ? (row.lyric.time, offset) : nil
            }

            var timedCueIndex = 0
            var minimumPlainCueIndex = 1
            return timed.enumerated().map { index, tagged in
                var row = tagged.lyric
                let timedCue = tagged.cue
                let startsHandoff = timedCue.map { $0.index != timedCueIndex } ?? false
                let text = timedText[index]
                let candidates = byText[text] ?? []
                let nearest = candidates.lazy.filter { startsHandoff || ($0.cue?.index ?? 0) >= minimumPlainCueIndex }.min {
                    abs($0.lyric.time - row.time) < abs($1.lyric.time - row.time)
                }
                let match = nearest.flatMap { abs($0.lyric.time - row.time) < matchTolerance ? $0 : nil }
                if startsHandoff, let timedCue {
                    timedCueIndex = timedCue.index
                    let activePlainCue: Cue?
                    if candidates.count == 1, timedCounts[text] == 1, let match {
                        // The matched row preserves the order of plain cues that share a timestamp.
                        activePlainCue = match.cue
                    } else {
                        let anchor = anchors.min { abs($0.time - timedCue.time) < abs($1.time - timedCue.time) }
                        let offset = anchor?.offset ?? 0
                        let plainTime = timedCue.time + offset
                        let cueAtMarker = plain.last { ($0.cue?.time ?? .infinity) <= plainTime + 0.0005 }?.cue
                        // The plain opener can correspond to the first timed row or follow a timed-only ad-lib.
                        if cueAtMarker == nil, index == 0, let opening = plain.first, let cue = opening.cue {
                            let openingTime = opening.lyric.time
                            let openingText = Self.normalized(opening.lyric.text)
                            let openingMatch = timed.indices.lazy.filter { candidate in
                                timedText[candidate] == openingText
                                    && abs(timed[candidate].lyric.time - openingTime) < matchTolerance
                            }.min {
                                abs(timed[$0].lyric.time + offset - openingTime)
                                    < abs(timed[$1].lyric.time + offset - openingTime)
                            }
                            let isTimedOpener = openingMatch.map { $0 == index }
                                ?? (openingTime <= row.time + offset + 0.0005)
                            activePlainCue = isTimedOpener ? cue : nil
                        } else {
                            activePlainCue = cueAtMarker
                        }
                    }
                    // An explicit handoff takes precedence over the plain cue active at that point.
                    if let activePlainCue { minimumPlainCueIndex = max(minimumPlainCueIndex, activePlainCue.index + 1) }
                } else if let matchedCue = match?.cue {
                    row.vocalPart = matchedCue.part
                    minimumPlainCueIndex = matchedCue.index
                }
                return row
            }
        }

        private func cue(_ marker: String) -> LyricVocalPart? {
            let label = Self.normalized(marker)
            guard (label.hasPrefix("(") && label.hasSuffix(")"))
                || (label.hasPrefix("[") && label.hasSuffix("]")) else { return nil }
            let name = String(label.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            if name == first { return .first }
            if name == second { return .second }
            let shared = name.indices.contains { index in
                guard "&+/、".contains(name[index]) else { return false }
                let left = name[..<index].trimmingCharacters(in: .whitespaces)
                let right = name[name.index(after: index)...].trimmingCharacters(in: .whitespaces)
                return (left == first && right == second) || (left == second && right == first)
            }
            return shared ? .together : nil
        }
    }

    static func parseWords(_ text: String) -> [LyricLine] {
        let linePattern = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\]"#)
        let wordPattern = try! NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)(.*?)(?=\(\d+,\d+,\d+\)|$)"#)
        var lines: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces) as NSString
            guard let match = linePattern.firstMatch(in: line as String, range: NSRange(location: 0, length: line.length)) else { continue }
            let start = (Double(line.substring(with: match.range(at: 1))) ?? 0) / 1000
            let body = NSRange(location: NSMaxRange(match.range), length: line.length - NSMaxRange(match.range))
            let words = wordPattern.matches(in: line as String, range: body).map { word in
                LyricWord(start: (Double(line.substring(with: word.range(at: 1))) ?? 0) / 1000,
                          duration: (Double(line.substring(with: word.range(at: 2))) ?? 0) / 1000,
                          text: line.substring(with: word.range(at: 3)))
            }
            let content = words.map(\.text).joined()
            guard !content.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            lines.append(LyricLine(time: start, text: content, words: words))
        }
        return lines.sorted { $0.time < $1.time }
    }

    static func parse(_ text: String) -> [LyricLine] {
        let timestamp = try! NSRegularExpression(pattern: #"\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]"#)
        let offsetPattern = try! NSRegularExpression(pattern: #"\[offset:([+-]?\d+)\]"#, options: .caseInsensitive)
        let source = text as NSString
        var offset = 0.0
        if let match = offsetPattern.firstMatch(in: text, range: NSRange(location: 0, length: source.length)) {
            offset = (Double(source.substring(with: match.range(at: 1))) ?? 0) / 1000
        }
        var lines: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw as NSString
            let matches = timestamp.matches(in: raw, range: NSRange(location: 0, length: line.length))
            guard let last = matches.last else { continue }
            let content = line.substring(from: NSMaxRange(last.range)).trimmingCharacters(in: .whitespaces)
            guard !content.isEmpty else { continue }
            for match in matches {
                let minutes = Double(line.substring(with: match.range(at: 1))) ?? 0
                let seconds = Double(line.substring(with: match.range(at: 2))) ?? 0
                let fractionRange = match.range(at: 3)
                let fraction = fractionRange.location == NSNotFound ? 0 : (Double("0." + line.substring(with: fractionRange)) ?? 0)
                lines.append(LyricLine(time: max(0, minutes * 60 + seconds + fraction + offset), text: content))
            }
        }
        // Translation lines can share a timestamp. Merge them to keep scroll IDs stable.
        let grouped = Dictionary(grouping: lines, by: \.time)
        return grouped.keys.sorted().map { time in
            LyricLine(time: time, text: grouped[time]!.map(\.text).joined(separator: "\n"))
        }
    }
}

func secureArtworkURL(_ raw: String?) -> URL? {
    guard let raw, var components = URLComponents(string: raw), components.host != nil,
          components.user == nil, components.password == nil,
          ["http", "https"].contains(components.scheme?.lowercased() ?? "") else { return nil }
    if components.scheme == "http" { components.scheme = "https" }
    return components.url
}

enum PreviewCatalog {
    static let playlists: [Playlist] = [
        Playlist(id: -1, name: "把日子调成慢速", artwork: "quiet", description: "轻轻按下播放，让世界慢下来。"),
        Playlist(id: -2, name: "落日之后", artwork: "dusk", description: "在天色与夜色的交界，留一点时间给自己。"),
        Playlist(id: -3, name: "听见，森林", artwork: "forest", description: "呼吸之间，是自然的回响。"),
        Playlist(id: -4, name: "城市夜航", artwork: "night", description: "戴上耳机，走进城市另一面。"),
        Playlist(id: -5, name: "周末的留白", artwork: "weekend", description: "今天的计划，是没有计划。"),
        Playlist(id: -6, name: "一些温柔时刻", artwork: "bloom", description: "收藏生活里微小的明亮。")
    ]
    static let songs: [Song] = [
        Song(id: -1, name: "风经过的地方", artist: "云间音乐", album: "把日子调成慢速", artwork: "quiet"),
        Song(id: -2, name: "傍晚六点半", artist: "云间音乐", album: "落日之后", artwork: "dusk"),
        Song(id: -3, name: "漫长的夏天", artist: "云间音乐", album: "听见，森林", artwork: "forest")
    ]
    static let lyrics: [LyricLine] = [
        LyricLine(time: 0, text: "风走过没有开灯的街"),
        LyricLine(time: 5, text: "落在还没寄出的信笺"),
        LyricLine(time: 11, text: "我听见远处慢下来的雨"),
        LyricLine(time: 17, text: "一滴一滴，数着窗边的夜"),
        LyricLine(time: 23, text: "留一点安静给明天"),
        LyricLine(time: 29, text: "让路上的灯慢慢熄灭")
    ]
}
