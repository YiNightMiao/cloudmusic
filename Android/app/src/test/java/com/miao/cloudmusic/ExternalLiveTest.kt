package com.miao.cloudmusic

import com.miao.cloudmusic.data.Cookies
import com.miao.cloudmusic.data.ExternalMusic
import com.miao.cloudmusic.data.Song
import com.miao.cloudmusic.data.Source
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Talks to the real services, without an account. */
class ExternalLiveTest {
    @Test
    fun kugouSearch() = runBlocking {
        val songs = ExternalMusic.songs("晴天 周杰伦", Source.Kugou, "")
        println("kugou: ${songs.size} ${songs.firstOrNull()}")
        assertTrue(songs.isNotEmpty())
    }

    @Test
    fun qqSearchAndLyrics() = runBlocking {
        val songs = ExternalMusic.songs("晴天", Source.QQ, "")
        println("qq: ${songs.size} ${songs.firstOrNull()}")
        assertTrue(songs.isNotEmpty())
        val lyrics = ExternalMusic.lyrics(songs.first(), "")
        println("qq lyrics: ${lyrics.size} ${lyrics.take(2)}")
        assertTrue(lyrics.isNotEmpty())
        val stream = runCatching { ExternalMusic.streamUrl(Source.QQ, songs.first().key!!, "") }
        println("qq stream: ${stream.map { it.take(60) }}")
    }

    @Test
    fun identifiersAndSessions() {
        val one = Song.external(Source.QQ, "abc", "a", emptyList(), null, null, 0.0)
        val two = Song.external(Source.Kugou, "abc", "a", emptyList(), null, null, 0.0)
        assertNotEquals(one.id, two.id)
        assertTrue(one.id > (1L shl 59))
        assertTrue(Cookies("uin=o0123456; qm_keyst=Q_H_L_1").isSignedIn(Source.QQ))
        assertEquals("123456", Cookies("uin=o0123456").qqAccount)
        assertFalse(Cookies("uin=o0123456").isSignedIn(Source.QQ))
        assertTrue(Cookies("KuGoo=KugooID%3D77%26t%3Dabc%26a_id%3D1014").isSignedIn(Source.Kugou))
        assertFalse(Cookies("kg_mid=x").isSignedIn(Source.Kugou))
    }
}
