package com.miao.cloudmusic.playback

import android.app.PendingIntent
import android.content.Intent
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.miao.cloudmusic.MainActivity
import com.miao.cloudmusic.data.Accounts
import com.miao.cloudmusic.data.ExternalMusic
import com.miao.cloudmusic.data.Library
import com.miao.cloudmusic.data.Song
import com.miao.cloudmusic.data.Source
import com.miao.cloudmusic.data.MusicException
import kotlinx.coroutines.runBlocking
import java.io.IOException

/** Owns the player so music keeps going, with system media controls, while the app is in the background. */
class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null

    @OptIn(UnstableApi::class)
    override fun onCreate() {
        super.onCreate()
        Library.attach(this)
        // Queue items carry the song's service and identifier. Stream addresses expire, so each one
        // is requested only when the player is about to load that song.
        val source = ResolvingDataSource.Factory(DefaultDataSource.Factory(this)) { spec ->
            if (spec.uri.scheme != SCHEME) return@Factory spec
            val address = try {
                runBlocking { resolve(spec.uri) }
            } catch (failure: MusicException) {
                throw IOException(failure.message)
            } ?: throw IOException("这首歌暂时无法播放，可能需要会员或没有版权。")
            spec.withUri(Uri.parse(address))
        }
        val player = ExoPlayer.Builder(this)
            .setMediaSourceFactory(DefaultMediaSourceFactory(source))
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),
                true,
            )
            .setHandleAudioBecomingNoisy(true)
            .build()
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        session = MediaSession.Builder(this, player).setSessionActivity(open).build()
    }

    // Only CloudMusic itself and trusted system controllers (notification, lock screen, Bluetooth)
    // may connect, so other apps cannot replace the queue.
    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) =
        session.takeIf { controllerInfo.packageName == packageName || controllerInfo.isTrusted }

    override fun onTaskRemoved(rootIntent: Intent?) {
        val player = session?.player
        if (player == null || !player.playWhenReady || player.mediaItemCount == 0) stopSelf()
    }

    override fun onDestroy() {
        session?.run {
            player.release()
            release()
        }
        session = null
        super.onDestroy()
    }

    companion object {
        const val SCHEME = "cloudmusic"

        /** `cloudmusic://<service>/<identifier>`, with the title, artist and length for finding the song elsewhere. */
        fun address(song: Song): Uri = Uri.Builder().scheme(SCHEME).authority(song.source.name)
            .appendPath(song.key ?: song.id.toString())
            .appendQueryParameter("name", song.name).appendQueryParameter("artist", song.artists.firstOrNull().orEmpty())
            .appendQueryParameter("seconds", song.duration.toString())
            .build()

        private suspend fun resolve(uri: Uri): String? {
            val source = Source.entries.firstOrNull { it.name == uri.authority } ?: throw MusicException("无法识别这首歌。")
            val key = uri.lastPathSegment ?: throw MusicException("无法识别这首歌。")
            val name = uri.getQueryParameter("name").orEmpty()
            val artist = uri.getQueryParameter("artist").orEmpty()
            val seconds = uri.getQueryParameter("seconds")?.toDoubleOrNull() ?: 0.0
            // Whichever service lists a song, another one may be the only one that will play it.
            if (source == Source.NetEase) {
                val own = try { Library.api.streamUrl(key.toLong()) } catch (failure: MusicException) {
                    return ExternalMusic.streamElsewhere(name, artist, seconds, Accounts::cookie) ?: throw failure
                }
                return own ?: ExternalMusic.streamElsewhere(name, artist, seconds, Accounts::cookie)
            }
            return try {
                ExternalMusic.streamUrl(source, key, Accounts.cookie(source))
            } catch (failure: MusicException) {
                // Other services withhold most streams without a login, so the same recording on
                // NetEase stands in when there is one.
                val match = ExternalMusic.onNetEase(Library.api, name, artist, seconds)
                match?.let { Library.api.streamUrl(it.id) } ?: throw failure
            }
        }
    }
}
