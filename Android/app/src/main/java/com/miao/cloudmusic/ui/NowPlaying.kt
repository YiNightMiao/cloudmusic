package com.miao.cloudmusic.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.FormatListBulleted
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.FastRewind
import androidx.compose.material.icons.rounded.FormatQuote
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.RepeatOne
import androidx.compose.material.icons.rounded.Translate
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.miao.cloudmusic.data.Song
import com.miao.cloudmusic.data.secureArtwork
import com.miao.cloudmusic.playback.Player
import kotlinx.coroutines.delay

private enum class Panel { Artwork, Lyrics, Queue }

/** The full-screen player. Its backdrop is the song's artwork, blurred until only colour remains. */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun NowPlaying(song: Song, modifier: Modifier = Modifier, pull: PlayerPull? = null) {
    var panel by rememberSaveable { mutableStateOf(Panel.Artwork) }
    var showTranslation by rememberSaveable { mutableStateOf(true) }
    var controlsHidden by remember { mutableStateOf(false) }
    var activity by remember { mutableIntStateOf(0) }
    val playing = Player.isPlaying
    // While lyrics play untouched the controls step aside, as they do in Apple Music.
    LaunchedEffect(panel, playing, activity) {
        if (panel != Panel.Lyrics || !playing) {
            controlsHidden = false
            return@LaunchedEffect
        }
        delay(4000)
        controlsHidden = true
    }

    Box(modifier.background(Color(0xFF1A1A1C)).pointerInput(Unit) { detectTapGestures { activity++ } }) {
        Crossfade(song.artwork, animationSpec = tween(700), label = "backdrop") { artwork ->
            AsyncImage(
                secureArtwork(artwork, 200), null, contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize().graphicsLayer { scaleX = 1.7f; scaleY = 1.7f }.blur(110.dp),
            )
        }
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.3f), Color.Black.copy(alpha = 0.46f), Color.Black.copy(alpha = 0.6f)))))

        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = 24.dp).padding(bottom = 6.dp)) {
            Box(Modifier.fillMaxWidth().height(30.dp), contentAlignment = Alignment.Center) {
                Box(Modifier.size(36.dp, 5.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.46f)))
            }
            SharedTransitionLayout(Modifier.weight(1f).fillMaxWidth()) {
                AnimatedContent(
                    panel, label = "panel",
                    transitionSpec = { fadeIn(tween(280, 80)) togetherWith fadeOut(tween(180)) },
                ) { shown ->
                    // The artwork and titles are the same elements on every panel, so they travel
                    // between the centre and the header instead of fading.
                    val art = Modifier.sharedElement(rememberSharedContentState("art"), this, boundsTransform = { _, _ -> settle(0.5f) })
                    val titles = Modifier.sharedBounds(rememberSharedContentState("titles"), this, boundsTransform = { _, _ -> settle(0.5f) })
                    if (shown == Panel.Artwork) {
                        Column(Modifier.fillMaxSize()) {
                            // The artwork settles back while paused and springs forward on play.
                            val scale by animateFloatAsState(if (playing) 1f else 0.78f, spring(dampingRatio = 0.68f, stiffness = 170f), label = "artwork")
                            BoxWithConstraints(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                                val side = minOf(maxWidth, maxHeight) - 8.dp
                                Artwork(
                                    song.artwork,
                                    art.size(side).graphicsLayer { scaleX = scale; scaleY = scale }
                                        .shadow(24.dp, RoundedCornerShape(12.dp), ambientColor = Color.Black, spotColor = Color.Black),
                                    corner = 12.dp, pixels = 800,
                                )
                            }
                            Titles(song, titles.padding(top = 18.dp, bottom = 14.dp), small = false)
                        }
                    } else {
                        Column(Modifier.fillMaxSize()) {
                            Row(Modifier.padding(bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                                Artwork(song.artwork, art.size(52.dp), corner = 7.dp, pixels = 800)
                                Spacer(Modifier.width(13.dp))
                                Titles(song, titles.weight(1f), small = true)
                            }
                            if (shown == Panel.Queue) Queue(Modifier.weight(1f))
                            else when {
                                Player.lyrics.isNotEmpty() -> LyricsView(
                                    Player.lyrics, showTranslation, Modifier.weight(1f).fillMaxWidth().padding(horizontal = 0.dp), pull,
                                ) {
                                    // The tap that brings the controls back must not also seek.
                                    val seek = !controlsHidden
                                    activity++
                                    seek
                                }
                                Player.lyricsLoading -> Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                                    CircularProgressIndicator(Modifier.size(26.dp), color = Color.White.copy(alpha = 0.7f), strokeWidth = 2.5.dp)
                                }
                                else -> Column(
                                    Modifier.weight(1f).fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.Center,
                                ) {
                                    Icon(Icons.Rounded.FormatQuote, null, Modifier.size(44.dp), tint = Color.White.copy(alpha = 0.64f))
                                    Text("暂无同步歌词", Modifier.padding(top = 12.dp), color = Color.White.copy(alpha = 0.64f), fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                                }
                            }
                        }
                    }
                }
            }
            AnimatedVisibility(
                !controlsHidden,
                enter = expandVertically(settle(0.45f)) + fadeIn(tween(250)),
                exit = shrinkVertically(settle(0.45f)) + fadeOut(tween(250)),
            ) {
                Column {
                    Scrubber { activity++ }
                    Row(
                        Modifier.fillMaxWidth().padding(vertical = 22.dp),
                        horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Control(Icons.Rounded.FastRewind, "上一首", 44) { activity++; Player.previous() }
                        Crossfade(playing, animationSpec = tween(160), label = "play") { on ->
                            Control(if (on) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (on) "暂停" else "播放", 58) { activity++; Player.toggle() }
                        }
                        Control(Icons.Rounded.FastForward, "下一首", 44) { activity++; Player.next() }
                    }
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically) {
                        Toggle(Icons.Rounded.FormatQuote, "歌词", panel == Panel.Lyrics) {
                            panel = if (panel == Panel.Lyrics) Panel.Artwork else Panel.Lyrics
                        }
                        if (panel == Panel.Lyrics && Player.lyrics.any { it.translation != null }) {
                            Toggle(Icons.Rounded.Translate, "翻译", showTranslation) { activity++; showTranslation = !showTranslation }
                        } else {
                            Toggle(Icons.Rounded.RepeatOne, "单曲循环", Player.repeatOne) { Player.toggleRepeat() }
                        }
                        Toggle(Icons.AutoMirrored.Rounded.FormatListBulleted, "播放队列", panel == Panel.Queue) {
                            panel = if (panel == Panel.Queue) Panel.Artwork else Panel.Queue
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Titles(song: Song, modifier: Modifier, small: Boolean) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(if (small) 1.dp else 3.dp)) {
        Text(song.name, color = Color.White, fontSize = if (small) 18.sp else 22.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(
            song.artistName, color = Color.White.copy(alpha = 0.68f), fontSize = if (small) 16.sp else 20.sp,
            maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun Control(icon: ImageVector, label: String, size: Int, onClick: () -> Unit) {
    Box(Modifier.size(72.dp, 60.dp).pressable(onClick, 0.84f), contentAlignment = Alignment.Center) {
        Icon(icon, label, Modifier.size(size.dp), tint = Color.White)
    }
}

@Composable
private fun Toggle(icon: ImageVector, label: String, on: Boolean, onClick: () -> Unit) {
    val fill by animateFloatAsState(if (on) 0.72f else 0f, tween(200), label = "toggle")
    Box(Modifier.size(46.dp, 44.dp).pressable(onClick, 0.86f), contentAlignment = Alignment.Center) {
        Box(Modifier.size(38.dp).clip(CircleShape).background(Color.White.copy(alpha = fill)), contentAlignment = Alignment.Center) {
            Icon(icon, label, Modifier.size(21.dp), tint = if (on) Color.Black.copy(alpha = 0.62f) else Color.White.copy(alpha = 0.7f))
        }
    }
}

@Composable
private fun Queue(modifier: Modifier = Modifier) {
    val queue = Player.queue
    val current = queue.indexOfFirst { it.id == Player.song?.id }
    val state = rememberLazyListState()
    LaunchedEffect(Unit) { if (current > 0) state.scrollToItem(current) }
    Column(modifier) {
        Text("接下来播放", Modifier.padding(top = 8.dp, bottom = 6.dp), color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
        LazyColumn(state = state) {
            itemsIndexed(queue, key = { _, item -> item.id }) { index, item ->
                Row(Modifier.fillMaxWidth().pressable({ Player.jump(index) }, 0.98f).padding(vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
                    Artwork(item.artwork, Modifier.size(48.dp), corner = 6.dp, pixels = 160)
                    Spacer(Modifier.width(13.dp))
                    Column(Modifier.weight(1f)) {
                        Text(item.name, color = Color.White, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(item.artistName, color = Color.White.copy(alpha = 0.6f), fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    if (index == current) Icon(Icons.Rounded.GraphicEq, "正在播放", Modifier.size(20.dp), tint = Color.White)
                }
                Box(Modifier.padding(start = 61.dp).fillMaxWidth().height(0.5.dp).background(Color.White.copy(alpha = 0.08f)))
            }
        }
    }
}

/** The progress bar. It has no knob; the whole bar thickens and brightens under the finger. */
@Composable
private fun Scrubber(onTouch: () -> Unit) {
    var position by remember { mutableFloatStateOf(0f) }
    var duration by remember { mutableFloatStateOf(0f) }
    var scrubbing by remember { mutableStateOf<Float?>(null) }
    var width by remember { mutableFloatStateOf(1f) }
    LaunchedEffect(Unit) {
        while (true) withFrameNanos {
            position = Player.position.toFloat()
            duration = Player.duration.toFloat()
        }
    }
    val shown = scrubbing ?: position
    val fraction = if (duration > 0) (shown / duration).coerceIn(0f, 1f) else 0f
    val grip by animateFloatAsState(if (scrubbing != null) 1f else 0f, if (scrubbing != null) smooth(500f) else jelly(300f), label = "grip")
    Column(
        Modifier.fillMaxWidth().onSizeChanged { width = it.width.toFloat().coerceAtLeast(1f) }
            .semantics {
                contentDescription = "播放进度"
                progressBarRangeInfo = ProgressBarRangeInfo(shown, 0f..duration.coerceAtLeast(0.001f))
                setProgress { target ->
                    Player.seek(target.coerceIn(0f, duration).toDouble())
                    true
                }
            }
            .pointerInput(duration) {
                detectHorizontalDragGestures(
                    onDragStart = { scrubbing = position; onTouch() },
                    onDragEnd = { scrubbing?.let { Player.seek(it.toDouble()) }; scrubbing = null; onTouch() },
                    onDragCancel = { scrubbing = null },
                ) { _, amount -> scrubbing = ((scrubbing ?: position) + amount / width * duration).coerceIn(0f, duration) }
            }
            .pointerInput(duration) {
                detectTapGestures { onTouch(); if (duration > 0) Player.seek((it.x / width * duration).toDouble()) }
            },
    ) {
        Box(Modifier.fillMaxWidth().height(24.dp), contentAlignment = Alignment.CenterStart) {
            Box(
                Modifier.fillMaxWidth().height(7.dp).graphicsLayer { scaleX = 1f + 0.025f * grip; scaleY = 1f + 0.9f * grip }
                    .clip(CircleShape).background(Color.White.copy(alpha = 0.22f))
            ) { Box(Modifier.fillMaxWidth(fraction).height(7.dp).background(Color.White.copy(alpha = 0.6f + 0.4f * grip.coerceIn(0f, 1f)))) }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            val tone = Color.White.copy(alpha = if (scrubbing != null) 0.92f else 0.6f)
            val weight = if (scrubbing != null) FontWeight.SemiBold else FontWeight.Medium
            Text(clock(shown), color = tone, fontSize = 11.sp, fontWeight = weight)
            Text("−" + clock((duration - shown).coerceAtLeast(0f)), color = tone, fontSize = 11.sp, fontWeight = weight)
        }
    }
}
