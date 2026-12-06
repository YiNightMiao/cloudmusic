package com.miao.cloudmusic

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import com.github.takahirom.roborazzi.captureRoboImage
import com.miao.cloudmusic.data.Library
import com.miao.cloudmusic.data.LyricLine
import com.miao.cloudmusic.data.LyricWord
import com.miao.cloudmusic.data.Playlist
import com.miao.cloudmusic.data.Song
import com.miao.cloudmusic.data.VocalPart
import com.miao.cloudmusic.playback.Player
import com.miao.cloudmusic.ui.App
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Renders the screens on the build machine so their layout can be looked at without a device. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], qualifiers = "w393dp-h852dp-night-xxhdpi")
class ScreenshotTest {
    @get:Rule val compose = createComposeRule()

    private val playlists = (1..12L).map { Playlist(it, "每日推荐歌单 $it", null, "为你挑选的好音乐", 30 + it.toInt(), 1) }
    private val song = Song(1, "STAY", listOf("The Kid LAROI", "Justin Bieber"), "F*CK LOVE 3", null, 141.0)
    private val lyrics = listOf(
        LyricLine(10.0, "I do the same thing I told you that I never would", "我做了曾对你说过绝不会做的事", vocalPart = VocalPart.First),
        LyricLine(
            13.0, "I told you I'd change", "我说过我会改变",
            listOf(LyricWord(13.0, 0.3, "I "), LyricWord(13.3, 0.4, "told "), LyricWord(13.7, 0.3, "you "), LyricWord(14.0, 0.4, "I'd "), LyricWord(14.4, 0.9, "change")),
            VocalPart.First,
        ),
        LyricLine(16.0, "Even when I knew I never could", "即便我知道我永远做不到", vocalPart = VocalPart.First),
        LyricLine(19.0, "I know that I can't find nobody else as good as you", "我知道再也找不到像你一样好的人", vocalPart = VocalPart.Second),
        LyricLine(23.0, "I need you to stay, need you to stay, hey", "我需要你留下", vocalPart = VocalPart.Second),
        LyricLine(27.0, "I get drunk, wake up, I'm wasted still", "我喝醉了 醒来依旧宿醉未醒", vocalPart = VocalPart.First),
    )

    /** The player redraws every frame, so the clock is stepped by hand instead of waiting for idle. */
    private fun shot(name: String, after: Long = 1500) {
        compose.mainClock.advanceTimeBy(after)
        compose.onRoot().captureRoboImage("build/shots/$name.png")
    }

    @Test
    fun home() {
        Library.preview(null, playlists, playlists)
        Player.preview(song, listOf(song), lyrics, 14.2)
        compose.mainClock.autoAdvance = false
        compose.setContent { App() }
        shot("home")
    }

    @Test
    fun player() {
        Library.preview(null, playlists, playlists)
        Player.preview(song, listOf(song), lyrics, 14.2)
        compose.mainClock.autoAdvance = false
        compose.setContent { App() }
        compose.mainClock.advanceTimeBy(500)
        compose.onAllNodesWithText("STAY", useUnmergedTree = true).onLast().performClick()
        shot("player-opening", 120)
        shot("player")
        compose.onNodeWithContentDescription("歌词").performClick()
        shot("lyrics")
    }
}
