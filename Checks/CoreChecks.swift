import Foundation
import AVFoundation

@main
struct CoreChecks {
    static func main() async {
        do { try await run() }
        catch {
            print("FAIL \(error.localizedDescription)")
            exit(1)
        }
    }

    static func run() async throws {
        let modern = Data(#"{"id":1,"name":"Song","ar":[{"id":2,"name":"Artist"}],"al":{"id":3,"name":"Album","picUrl":"http://p1.music.126.net/cover.jpg"},"dt":185500}"#.utf8)
        let legacy = Data(#"{"id":2,"name":"Older Song","artists":[{"name":"Artist"}],"album":{"name":"Album"},"duration":200000}"#.utf8)
        let song = try JSONDecoder().decode(Song.self, from: modern)
        let older = try JSONDecoder().decode(Song.self, from: legacy)
        precondition(song.artistName == "Artist" && song.duration == 185.5)
        precondition(song.artworkURL?.scheme == "https")
        precondition(older.duration == 200 && older.album?.name == "Album")
        precondition(PreviewCatalog.playlists.count == 6)
        print("PASS modern and legacy song decoding, preview catalog")

        let lyrics = LyricParser.parse("[offset:-500]\n[ar:Someone]\n[00:01.50][01:02.125]Hello\n[00:01.50]你好\n[00:05]World\n[00:06.9]Again\n[00:09.00]")
        precondition(lyrics.count == 4)
        precondition(lyrics[0].time == 1 && lyrics[0].text == "Hello\n你好")
        precondition(lyrics[1].time == 4.5)
        precondition(abs(lyrics[2].time - 6.4) < 0.001)
        precondition(lyrics[3].time == 61.625)
        precondition(LyricParser.parse("[00:00.00]纯音乐，请欣赏").count == 1)
        precondition(LyricParser.parse("").isEmpty)
        print("PASS lyric timestamps, repeated timestamps, translation, offset and empty input")

        let composed = LyricParser.compose(
            lrc: "[00:01.00]君の名は\n[00:04.00]次の行",
            translation: "[00:01.05]你的名字\n[00:04.00]//",
            words: "{\"t\":0,\"c\":[{\"tx\":\"作词\"}]}\n[1000,2000](1000,500,0)君の(1500,1500,0)名は\n[4000,1000](4000,1000,0)次の行")
        precondition(composed.count == 2 && composed[0].text == "君の名は" && composed[0].words.count == 2)
        precondition(composed[0].translation == "你的名字" && composed[1].translation == nil)
        precondition(composed[0].sungCharacters(at: 1.25) == 1 && composed[0].sungCharacters(at: 3) == 4)
        print("PASS word-timed lyrics, translation matching and sung progress")

        let withRest = LyricLine(time: 2, text: "等你", words: [
            LyricWord(start: 2, duration: 0.5, text: "等"),
            LyricWord(start: 3.5, duration: 1.5, text: "你")
        ])
        let timed = withRest.karaokeSegments(estimatedDuration: 5)
        precondition(timed == withRest.words)
        precondition(timed[0].progress(at: 3) == 1 && timed[1].progress(at: 3) == 0)
        precondition(timed[1].progress(at: 4.25) == 0.5)
        let untimed = LyricLine(time: 2, text: "等一等， 再出发")
        let estimated = untimed.karaokeSegments(estimatedDuration: 4)
        precondition(estimated.count == 2 && estimated.map(\.text).joined() == untimed.text)
        precondition(estimated[0].start + estimated[0].duration < estimated[1].start)
        precondition(abs(estimated[1].start + estimated[1].duration - 6) < 0.001)
        print("PASS held lyric notes, timed rests and estimated phrase breaks")

        let duetLRC = """
        [00:01.00](First Singer)
        [00:01.00]Hello (again)
        [00:03.00](Second Singer)
        [00:03.10]Your turn
        [00:05.00](Second Singer & First Singer)
        [00:05.10]Together
        """
        let duetYRC = """
        [900,200](900,200,0)（First Singer）
        [1100,500](1100,200,0)Hello (1300,300,0)(again)
        [3000,100](3000,100,0)（Second Singer）
        [3100,500](3100,500,0)Your turn
        [5000,100](5000,100,0)（First Singer & Second Singer）
        [5100,500](5100,500,0)Together
        """
        let singers = ["First Singer", "Second Singer"]
        let plainDuet = LyricParser.compose(lrc: duetLRC, translation: "[00:03.10]你来唱",
                                          words: nil, artistNames: singers)
        precondition(plainDuet.map(\.vocalPart) == [.first, .second, .together])
        precondition(plainDuet[0].text == "Hello (again)" && plainDuet[1].translation == "你来唱")
        let timedRows = LyricParser.parseWords(duetYRC)
        precondition(timedRows[1].text == plainDuet[0].text && timedRows[1].words.count == 2)
        let timedDuet = LyricParser.compose(lrc: duetLRC, translation: nil,
                                           words: duetYRC, artistNames: singers)
        precondition(timedDuet.map(\.vocalPart) == [.first, .second, .together])
        precondition(timedDuet[0].words == timedRows[1].words)
        let unmarkedYRC = duetYRC.split(separator: "\n").filter { !$0.contains("（") }.joined(separator: "\n")
        let fallbackDuet = LyricParser.compose(lrc: duetLRC, translation: nil,
                                               words: unmarkedYRC, artistNames: singers)
        precondition(fallbackDuet == timedDuet)
        let unmatchedYRC = unmarkedYRC.replacingOccurrences(of: "Your turn", with: "Your turn!")
        let unmatchedDuet = LyricParser.compose(lrc: duetLRC, translation: nil, words: unmatchedYRC, artistNames: singers)
        precondition(unmatchedDuet.map(\.vocalPart) == [.first, nil, .together],
                     "An inferred cue must label only rows with a plain-text match")
        let partialYRC = duetYRC.split(separator: "\n").filter { !$0.hasPrefix("[3000,100]") }.joined(separator: "\n")
        let partialDuet = LyricParser.compose(lrc: duetLRC, translation: nil,
                                              words: partialYRC, artistNames: singers)
        precondition(partialDuet == timedDuet)
        let conflictingYRC = partialYRC.replacingOccurrences(of: "（First Singer）", with: "（Second Singer）")
        let conflictingLRC = duetLRC.replacingOccurrences(of: "[00:03.00](Second Singer)\n", with: "")
        let conflictingDuet = LyricParser.compose(lrc: conflictingLRC, translation: nil,
                                                  words: conflictingYRC, artistNames: singers)
        precondition(conflictingDuet.map(\.vocalPart) == [.second, .second, .together],
                     "An older plain cue must not undo an explicit timed handoff")
        let unmatchedHandoffYRC = conflictingYRC
            .replacingOccurrences(of: "Hello (1300,300,0)(again)", with: "Hello!")
            .replacingOccurrences(of: "[5000,100](5000,100,0)（First Singer & Second Singer）\n", with: "")
        let unmatchedHandoff = LyricParser.compose(lrc: conflictingLRC, translation: nil,
                                                   words: unmatchedHandoffYRC, artistNames: singers)
        precondition(unmatchedHandoff.first?.text == "Hello!" && unmatchedHandoff.map(\.vocalPart) == [.second, .second, .together],
                     "A timed handoff also holds when its first row has no plain-text match")
        let shiftedHandoff = LyricParser.compose(
            lrc: "[00:01.00](First Singer)\n[00:01.10]Hello\n[00:01.50](Second Singer)\n[00:02.00]Your turn",
            translation: nil,
            words: "[1750,100](1750,100,0)（First Singer）\n[1850,200](1850,200,0)Hello!\n[2750,200](2750,200,0)Your turn",
            artistNames: singers)
        precondition(shiftedHandoff.map(\.vocalPart) == [.first, .second],
                     "A nearby text match aligns clocks when a timed handoff has no text match")
        let shiftedConflict = LyricParser.compose(
            lrc: "[00:01.00](Second Singer)\n[00:01.10]Hello\n[00:02.00]Your turn",
            translation: nil,
            words: "[250,100](250,100,0)（First Singer）\n[350,200](350,200,0)Hello!\n[1250,200](1250,200,0)Your turn",
            artistNames: singers)
        precondition(shiftedConflict.map(\.vocalPart) == [.first, .first],
                     "A shifted clock must not let an older plain cue override a timed handoff")
        let delayedFirstRow = LyricParser.compose(
            lrc: "[00:01.00](First Singer)\n[00:01.35]Hello\n[00:01.50](Second Singer)\n[00:02.00]Your turn",
            translation: nil,
            words: "[800,100](800,100,0)（First Singer）\n[1400,200](1400,200,0)Hello!\n[1800,200](1800,200,0)Your turn",
            artistNames: singers)
        precondition(delayedFirstRow.map(\.vocalPart) == [.first, .second],
                     "A plain cue after the timed marker stays eligible during the lead-in")
        let untaggedRepeat = LyricParser.compose(
            lrc: "[00:01.10]Oh\n[00:01.30](Second Singer)\n[00:01.90]Oh\n[00:02.20]Stay",
            translation: nil,
            words: "[1350,100](1350,100,0)（First Singer）\n[1450,200](1450,200,0)Oh\n[2200,200](2200,200,0)Stay",
            artistNames: singers)
        precondition(untaggedRepeat.map(\.vocalPart) == [.first, .first],
                     "An untagged repeat cannot bypass the timed handoff boundary")
        let taggedRepeat = LyricParser.compose(
            lrc: "[00:01.00](First Singer)\n[00:01.10]Oh\n[00:01.50](Second Singer)\n[00:01.60]Oh\n[00:02.00]Your turn",
            translation: nil,
            words: "[800,100](800,100,0)（First Singer）\n[1400,200](1400,200,0)Oh\n[1800,200](1800,200,0)Your turn",
            artistNames: singers)
        precondition(taggedRepeat.map(\.vocalPart) == [.first, .second],
                     "A repeated line cannot move the handoff past a later plain cue")
        let sharedOpeningTimestamp = LyricParser.compose(
            lrc: "[00:01.00]Hello\n[00:01.00](Second Singer)\n[00:02.00]Stay",
            translation: nil,
            words: "[1000,100](1000,100,0)（First Singer）\n[1000,200](1000,200,0)Hello\n[2000,200](2000,200,0)Stay",
            artistNames: singers)
        precondition(sharedOpeningTimestamp.map(\.vocalPart) == [.first, .second],
                     "A unique match retains the source order of cues at the same timestamp")
        let standaloneOpeningCue = LyricParser.compose(
            lrc: "[00:00.95](First Singer)\n[00:01.00]Hello\n[00:02.00]Stay",
            translation: nil,
            words: "[900,100](900,100,0)（Second Singer）\n[1100,200](1100,200,0)Hello!\n[2000,200](2000,200,0)Stay",
            artistNames: singers)
        precondition(standaloneOpeningCue.map(\.vocalPart) == [.second, .second],
                     "A standalone plain opening cue cannot undo the timed opening cue")
        let timedOnlyOpener = LyricParser.compose(
            lrc: "[00:00.95](Second Singer)\n[00:01.00]Your turn\n[00:02.00]Your turn\n[00:03.00]Stay",
            translation: nil,
            words: "[900,100](900,100,0)（First Singer）\n[1100,100](1100,100,0)Oh\n[1200,200](1200,200,0)Your turn\n[2000,200](2000,200,0)Your turn\n[3000,200](3000,200,0)Stay",
            artistNames: singers)
        precondition(timedOnlyOpener.map(\.vocalPart) == [.first, .second, .second, .second],
                     "A timed-only opener must leave the next matched line's singer cue eligible")
        let repeatedOpener = LyricParser.compose(
            lrc: "[00:00.95](Second Singer)\n[00:01.00]Oh\n[00:01.50]Stay",
            translation: nil,
            words: "[900,100](900,100,0)（First Singer）\n[1000,200](1000,200,0)Oh\n[1400,100](1400,100,0)Oh\n[1500,200](1500,200,0)Stay",
            artistNames: singers)
        precondition(repeatedOpener.map(\.vocalPart) == [.first, .first, .first],
                     "A later repeat cannot displace the best match on the timed opener")
        let repeatedDuet = LyricParser.compose(
            lrc: "[00:09.00](Second Singer)\n[00:10.00]Oh\n[00:10.20](First Singer)\n[00:10.30]Hey\n[00:10.80]Oh",
            translation: nil, words: "[9500,300](9500,300,0)Oh\n[9800,500](9800,500,0)Hey\n[10300,400](10300,400,0)Oh",
            artistNames: singers)
        precondition(repeatedDuet.map(\.vocalPart) == [.second, .first, .first])
        let sharedTimestamp = LyricParser.compose(
            lrc: "[00:01](First Singer)\n[00:03]Your turn\n[00:03](AC/DC)\n[00:04]My answer\n[00:05](First Singer & AC/DC)\n[00:06]Together",
            translation: "[00:04.00](AC/DC)\n[00:04.25]回答\n[00:06.00](First Singer & AC/DC)\n[00:06.00]一起",
            words: nil, artistNames: ["First Singer", "AC/DC"])
        precondition(sharedTimestamp.map(\.text) == ["Your turn", "My answer", "Together"])
        precondition(sharedTimestamp.map(\.vocalPart) == [.first, .second, .together])
        precondition(sharedTimestamp.map(\.translation) == [nil, "回答", "一起"])
        let unmarked = LyricParser.compose(lrc: "[00:01](Again)\n[00:02]Your turn", translation: nil,
                                          words: nil, artistNames: singers)
        precondition(unmarked.count == 2 && unmarked.allSatisfy { $0.vocalPart == nil })
        let cuesOnly = LyricParser.compose(lrc: "[00:01](First Singer)", translation: "[00:01]你好",
                                          words: nil, artistNames: singers)
        precondition(cuesOnly.isEmpty)
        print("PASS duet cues, plain and timed alignment, and parenthesized lyrics")

        let seekLines = [LyricLine(time: 0, text: "First"), LyricLine(time: 1.234, text: "Second")]
        let seekTarget = CMTime(seconds: seekLines[1].time, preferredTimescale: 1_000)
        precondition(seekTarget.seconds == seekLines[1].time)
        precondition(LyricLine.activeIndex(in: seekLines, at: seekTarget.seconds - 1.0 / 44_100) == 1)
        precondition(LyricLine.activeIndex(in: seekLines, at: 1.233) == 0)
        print("PASS millisecond lyric seeks and sample rounding")

        for address in ["https://api.example.com", "https://api.example.com/ncm", "http://127.0.0.1:3000", "http://192.168.1.5:3000", "http://10.0.0.2", "http://172.16.0.1", "http://music.local:3000"] {
            _ = try APIClient.validatedURL(address)
        }
        for address in ["https://", "file:///tmp/anything", "http://example.com", "https://user:pass@example.com", "http://10.example.com", "https://example.com?cookie=123", "http://172.32.0.1"] {
            do {
                _ = try APIClient.validatedURL(address)
                fatalError("Unexpectedly accepted invalid server address")
            } catch is MusicError { }
        }
        print("PASS backend URL validation and local HTTP boundaries")

        for code in 800...803 {
            let response = try JSONDecoder().decode(QRCheckResponse.self, from: Data("{\"code\":\(code)}".utf8))
            precondition(response.code == code)
        }
        print("PASS all QR login status representations")

        let pages = [
            0: #"{ "playlist": [{"id":1,"name":"Created","userId":7},{"id":2,"name":"Saved","userId":8,"subscribed":true}], "more":true }"#,
            2: #"{ "playlist": [{"id":2,"name":"Saved"},{"id":3,"name":"Second page","subscribed":true}], "more":true }"#,
            4: #"{ "playlists": [{"id":3,"name":"Repeated page"}], "more":true }"#
        ]
        var offsets = [Int]()
        let personal = try await UserPlaylistPage.load { offset in
            offsets.append(offset)
            return try JSONDecoder().decode(UserPlaylistPage.self, from: Data(pages[offset]!.utf8))
        }
        precondition(offsets == [0, 2, 4] && personal.map(\.id) == [1, 2, 3])
        precondition(!personal[0].isCollected(by: 7) && personal[1].isCollected(by: 7) && personal[2].isCollected(by: 7))
        print("PASS personal playlist response, pagination, deduplication and ownership")

        let api = APIClient(baseURL: CommandLine.arguments.contains("--gateway") ? URL(string: "http://127.0.0.1:3000") : nil)
        if CommandLine.arguments.contains("--live") {
            let playlists = try await api.playlists()
            precondition(!playlists.isEmpty)
            print("PASS live API recommendation decoding (\(playlists.count) playlists)")
            let result = try await api.search("陈奕迅")
            precondition(!(result.songs ?? []).isEmpty)
            print("PASS live API search decoding (\(result.songs?.count ?? 0) songs)")
            let songs = try await api.songs(playlistID: playlists[0].id)
            precondition(!songs.isEmpty)
            print("PASS live API playlist tracks (\(songs.count) songs)")
            let lines = try await api.lyrics(songID: songs[0].id)
            print("PASS live API lyric decoding (\(lines.count) lines)")
            if let lemon = try await api.search("Lemon 米津玄師").songs?.first {
                let lemonLines = try await api.lyrics(songID: lemon.id)
                let album = try await api.album(id: lemon.album?.id ?? 0)
                print("PASS live word lyrics (\(lemonLines.filter { !$0.words.isEmpty }.count) timed, \(lemonLines.filter { $0.translation != nil }.count) translated of \(lemonLines.count)); album \(album.album.name) \(album.songs?.count ?? 0) songs")
            }
        }
        if CommandLine.arguments.contains("--qr") {
            let key: QRKeyResponse = try await api.request("login/qr/key")
            let qr: QRCreateResponse = try await api.request("login/qr/create", parameters: ["key": key.data.unikey])
            precondition(URL(string: qr.data.qrurl)?.host == "music.163.com")
            let check: QRCheckResponse = try await api.request("login/qr/check", parameters: ["key": key.data.unikey, "noCookie": "true"])
            precondition(check.code == 801)
            print("PASS live QR generation and waiting-for-scan response")
        }
        if CommandLine.arguments.contains("--stream") {
            let args = CommandLine.arguments
            let id = args.firstIndex(of: "--stream").flatMap { args.dropFirst($0 + 1).first }.flatMap(Int.init)
            let url = try await api.streamURL(songID: id ?? 33894312)
            let asset = AVURLAsset(url: url)
            let playable = try await asset.load(.isPlayable)
            let duration = try await asset.load(.duration).seconds
            precondition(playable && duration.isFinite && duration > 0)
            print("PASS live stream URL and AVFoundation media loading (\(Int(duration)) seconds)")
        }
    }
}
