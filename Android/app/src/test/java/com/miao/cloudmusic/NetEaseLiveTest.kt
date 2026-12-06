package com.miao.cloudmusic

import com.miao.cloudmusic.data.LyricParser
import com.miao.cloudmusic.data.NetEase
import com.miao.cloudmusic.data.VocalPart
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Guest requests against the real service: these fail when NetEase or the network is unavailable. */
class NetEaseLiveTest {
    private val api = NetEase()

    @Test fun guestBrowsingSearchAndLyrics() = runBlocking {
        val playlists = api.recommendedPlaylists(6)
        assertTrue("recommended playlists", playlists.isNotEmpty())
        val tracks = api.playlistSongs(playlists.first().id, limit = 20)
        assertTrue("playlist songs", tracks.isNotEmpty())

        val songs = api.search("STAY The Kid LAROI")
        assertTrue("search results", songs.isNotEmpty())
        val stay = songs.first { it.artists.size == 2 }
        val lyrics = api.lyrics(stay)
        assertTrue("lyrics", lyrics.size > 10)
        println("${stay.name} — ${stay.artistName}: ${lyrics.size} lines, " +
            "${lyrics.count { it.words.isNotEmpty() }} with word timing, " +
            "${lyrics.count { it.translation != null }} translated, parts ${lyrics.groupingBy { it.vocalPart }.eachCount()}")
        println("stream: ${api.streamUrl(stay.id)?.take(60)}")

        val key = api.qrKey()
        assertEquals("a new QR code waits for a scan", 801, api.qrStatus(key))
    }

    @Test fun duetMarkersChooseSides() {
        val lines = LyricParser.compose(
            lrc = "[00:01.00](A)\n[00:01.00]one\n[00:02.00]two\n[00:03.00](B)\n[00:03.00]three\n[00:04.00](A & B)\n[00:04.00]four",
            translation = "[00:02.00]二", words = null, artists = listOf("A", "B"),
        )
        assertEquals(listOf("one", "two", "three", "four"), lines.map { it.text })
        assertEquals(listOf(VocalPart.First, VocalPart.First, VocalPart.Second, VocalPart.Together), lines.map { it.vocalPart })
        assertEquals("二", lines[1].translation)
    }

    @Test fun wordTimingIsParsed() {
        val line = LyricParser.parseWords("[1000,900](1000,400,0)I (1400,500,0)do").single()
        assertEquals("I do", line.text)
        assertEquals(1.4, line.words[1].start, 1e-9)
    }
}
