package com.miao.cloudmusic.playback

import android.content.ComponentName
import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player as MediaPlayer
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import com.miao.cloudmusic.data.Accounts
import com.miao.cloudmusic.data.ExternalMusic
import com.miao.cloudmusic.data.Library
import com.miao.cloudmusic.data.Source
import com.miao.cloudmusic.data.LyricLine
import com.miao.cloudmusic.data.MusicException
import com.miao.cloudmusic.data.Song
import com.miao.cloudmusic.data.secureArtwork
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** What the interface shows about playback. It drives the player that lives in [PlaybackService]. */
object Player {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var controller: MediaController? = null
    private var pending: (() -> Unit)? = null
    private var connecting: ListenableFuture<MediaController>? = null
    private var lyricsJob: Job? = null

    var queue by mutableStateOf<List<Song>>(emptyList())
        private set
    var song by mutableStateOf<Song?>(null)
        private set
    var isPlaying by mutableStateOf(false)
        private set
    var isBuffering by mutableStateOf(false)
        private set
    var lyrics by mutableStateOf<List<LyricLine>>(emptyList())
        private set
    var lyricsLoading by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
    var repeatOne by mutableStateOf(false)
        private set
    private var previewPosition: Double? = null

    /** Seconds. Read it once per frame; it is not observable. */
    val position: Double get() = previewPosition ?: (controller?.currentPosition ?: 0L).coerceAtLeast(0L) / 1000.0

    /** Seconds, falling back to the catalogue length until the stream reports its own. */
    val duration: Double
        get() = controller?.duration?.takeIf { it > 0 }?.div(1000.0) ?: song?.duration ?: 0.0

    fun attach(context: Context) {
        if (controller != null || pending != null) return
        val app = context.applicationContext
        val future = MediaController.Builder(app, SessionToken(app, ComponentName(app, PlaybackService::class.java)))
            .buildAsync()
        pending = {}
        connecting = future
        future.addListener({
            if (connecting !== future) return@addListener
            connecting = null
            val connected = runCatching { future.get() }.getOrNull() ?: return@addListener
            controller = connected
            connected.addListener(listener)
            sync()
            pending?.invoke()
            pending = null
        }, MoreExecutors.directExecutor())
    }

    /** Unbinds from the service so it can stop once nothing is playing. */
    fun detach() {
        controller?.run {
            removeListener(listener)
            release()
        }
        controller = null
        pending = null
        connecting?.let(MediaController::releaseFuture)
        connecting = null
    }

    fun play(song: Song, queue: List<Song>) {
        val start = queue.indexOfFirst { it.id == song.id }.coerceAtLeast(0)
        val songs = queue.ifEmpty { listOf(song) }
        val action = {
            this.queue = songs
            error = null
            controller?.run {
                setMediaItems(songs.map(::item), start, 0L)
                prepare()
                play()
            }
            Unit
        }
        if (controller == null) pending = action else action()
    }

    fun toggle() {
        val player = controller ?: return
        // While buffering `isPlaying` is false even though playback is requested, so pausing
        // follows the request rather than the audio.
        if (isPlaying) player.pause()
        else {
            if (player.playbackState == MediaPlayer.STATE_IDLE) player.prepare()
            player.play()
        }
    }

    fun next() {
        controller?.run {
            seekToNextMediaItem()
            recover()
        }
    }

    fun previous() {
        val player = controller ?: return
        // As in Apple Music, going back first restarts a song that is already under way.
        if (player.currentPosition > 3000 || !player.hasPreviousMediaItem()) player.seekTo(0)
        else player.seekToPreviousMediaItem()
        player.recover()
    }

    fun toggleRepeat() {
        repeatOne = !repeatOne
        controller?.repeatMode = if (repeatOne) MediaPlayer.REPEAT_MODE_ONE else MediaPlayer.REPEAT_MODE_OFF
    }

    /** Shows a fixed moment of a song so the player can be rendered without the playback service. */
    internal fun preview(song: Song?, queue: List<Song>, lyrics: List<LyricLine>, position: Double, playing: Boolean = true) {
        this.song = song
        this.queue = queue
        this.lyrics = lyrics
        lyricsLoading = false
        isPlaying = playing
        previewPosition = position
    }

    fun seek(seconds: Double) { controller?.seekTo((seconds * 1000).toLong()) }

    fun jump(index: Int) {
        controller?.run {
            seekTo(index, 0L)
            recover()
            play()
        }
    }

    /** A failed load leaves the player idle; switching songs should load the new one. */
    private fun MediaController.recover() {
        if (playbackState == MediaPlayer.STATE_IDLE) prepare()
    }

    private fun item(song: Song) = MediaItem.Builder()
        .setMediaId(song.id.toString())
        .setUri(PlaybackService.address(song))
        .setMediaMetadata(
            MediaMetadata.Builder()
                .setTitle(song.name)
                .setArtist(song.artistName)
                .setAlbumTitle(song.album)
                .setArtworkUri(secureArtwork(song.artwork, 600)?.let(Uri::parse))
                .build()
        )
        .build()

    private fun sync() {
        val player = controller ?: return
        // A song that failed to load leaves the player idle, still asked to play.
        isPlaying = player.playWhenReady && player.playbackState != MediaPlayer.STATE_ENDED &&
            player.playbackState != MediaPlayer.STATE_IDLE
        isBuffering = player.playbackState == MediaPlayer.STATE_BUFFERING
        val id = player.currentMediaItem?.mediaId?.toLongOrNull()
        val current = queue.firstOrNull { it.id == id }
        if (current?.id != song?.id) {
            song = current
            loadLyrics(current)
        }
    }

    private fun loadLyrics(song: Song?) {
        lyricsJob?.cancel()
        lyrics = emptyList()
        lyricsLoading = song != null
        if (song == null) return
        lyricsJob = scope.launch {
            val lines = try {
                if (song.source == Source.NetEase) Library.api.lyrics(song)
                else {
                    val own = try { ExternalMusic.lyrics(song, Accounts.cookie(song.source)) } catch (_: MusicException) { emptyList() }
                    // A service that withholds the song withholds its lyrics too; NetEase may have both.
                    own.ifEmpty {
                        ExternalMusic.onNetEase(Library.api, song.name, song.artists.firstOrNull().orEmpty(), song.duration)
                            ?.let { Library.api.lyrics(it) }.orEmpty()
                    }
                }
            } catch (_: MusicException) { emptyList() }
            lyrics = lines
            lyricsLoading = false
        }
    }

    private val listener = object : MediaPlayer.Listener {
        override fun onEvents(player: MediaPlayer, events: MediaPlayer.Events) = sync()

        override fun onPlayerError(failure: PlaybackException) {
            // The service explains unplayable songs in the cause of the load error.
            var cause: Throwable? = failure
            while (cause?.cause != null) cause = cause.cause
            error = cause?.message?.takeIf { it.any { character -> character.code > 0x2E80 } }
                ?: "播放失败，请稍后再试。"
        }
    }
}
