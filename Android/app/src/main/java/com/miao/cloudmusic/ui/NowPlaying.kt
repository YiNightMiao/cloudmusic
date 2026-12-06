package com.miao.cloudmusic.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.Crossfade
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.FastRewind
import androidx.compose.material.icons.rounded.FormatQuote
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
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
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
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

/** The full-screen player. Its backdrop is the song's artwork, blurred until only colour remains. */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun NowPlaying(song: Song, modifier: Modifier = Modifier) {
    var showLyrics by rememberSaveable { mutableStateOf(false) }
    Box(modifier.background(Color(0xFF1A1A1C))) {
        Crossfade(song.artwork, animationSpec = tween(700), label = "backdrop") { artwork ->
            AsyncImage(
                secureArtwork(artwork, 200), null, contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize().graphicsLayer { scaleX = 1.6f; scaleY = 1.6f }.blur(90.dp),
            )
        }
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.28f), Color.Black.copy(alpha = 0.55f)))))

        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
            Box(Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 10.dp), contentAlignment = Alignment.Center) {
                Box(Modifier.size(36.dp, 5.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.45f)))
            }
            SharedTransitionLayout(Modifier.weight(1f).fillMaxWidth()) {
                AnimatedContent(
                    showLyrics, label = "page",
                    transitionSpec = { fadeIn(tween(260, 90)) togetherWith fadeOut(tween(180)) },
                ) { lyrics ->
                    // The artwork and titles are the same elements on both pages, so they travel
                    // between the centre and the header instead of fading.
                    val art = Modifier.sharedElement(rememberSharedContentState("art"), this, boundsTransform = { _, _ -> smooth(260f) })
                    val titles = Modifier.sharedBounds(rememberSharedContentState("titles"), this, boundsTransform = { _, _ -> smooth(260f) })
                    if (lyrics) {
                        Column(Modifier.fillMaxSize()) {
                            Row(Modifier.padding(horizontal = 24.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                                Artwork(song.artwork, art.size(56.dp), corner = 8.dp, pixels = 600)
                                Spacer(Modifier.width(12.dp))
                                Titles(song, titles.weight(1f), small = true)
                            }
                            when {
                                Player.lyrics.isNotEmpty() -> LyricsView(Player.lyrics, Modifier.weight(1f))
                                else -> Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                                    Text(if (Player.lyricsLoading) "正在载入歌词…" else "暂无歌词", color = Color.White.copy(alpha = 0.6f), fontSize = 17.sp)
                                }
                            }
                        }
                    } else {
                        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.Center) {
                            // Apple Music lets the artwork settle back while paused and spring forward on play.
                            val scale by animateFloatAsState(
                                if (Player.isPlaying) 1f else 0.8f, spring(dampingRatio = 0.72f, stiffness = 180f), label = "artwork",
                            )
                            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                                Artwork(
                                    song.artwork,
                                    art.padding(horizontal = 28.dp).fillMaxWidth()
                                        .graphicsLayer { scaleX = scale; scaleY = scale }
                                        .shadow(28.dp, RoundedCornerShape(14.dp), ambientColor = Color.Black, spotColor = Color.Black),
                                    corner = 14.dp, pixels = 800,
                                )
                            }
                            Titles(song, titles.padding(horizontal = 28.dp, vertical = 8.dp), small = false)
                        }
                    }
                }
            }
            Scrubber(Modifier.padding(horizontal = 28.dp))
            Row(
                Modifier.fillMaxWidth().padding(vertical = 14.dp),
                horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically,
            ) {
                Control(Icons.Rounded.FastRewind, "上一首", 44) { Player.previous() }
                Crossfade(Player.isPlaying, animationSpec = tween(160), label = "play") { playing ->
                    Control(if (playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (playing) "暂停" else "播放", 60) { Player.toggle() }
                }
                Control(Icons.Rounded.FastForward, "下一首", 44) { Player.next() }
            }
            Box(Modifier.fillMaxWidth().padding(bottom = 10.dp), contentAlignment = Alignment.Center) {
                Box(
                    Modifier.size(40.dp).clip(RoundedCornerShape(10.dp))
                        .background(if (showLyrics) Color.White.copy(alpha = 0.9f) else Color.Transparent)
                        .pressable({ showLyrics = !showLyrics }, 0.88f),
                    contentAlignment = Alignment.Center,
                ) { Icon(Icons.Rounded.FormatQuote, "歌词", tint = if (showLyrics) Color.Black else Color.White.copy(alpha = 0.75f)) }
            }
        }
    }
}

@Composable
private fun Titles(song: Song, modifier: Modifier, small: Boolean) {
    Column(modifier) {
        Text(
            song.name, color = Color.White, fontSize = if (small) 17.sp else 22.sp,
            fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
        Text(
            song.artistName, color = Color.White.copy(alpha = 0.62f), fontSize = if (small) 15.sp else 19.sp,
            maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun Control(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, size: Int, onClick: () -> Unit) {
    Box(Modifier.size(72.dp).pressable(onClick, 0.82f), contentAlignment = Alignment.Center) {
        Icon(icon, label, Modifier.size(size.dp), tint = Color.White)
    }
}

/** The progress bar thickens while it is held, as on iOS. */
@Composable
private fun Scrubber(modifier: Modifier = Modifier) {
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
    val thickness by animateFloatAsState(if (scrubbing != null) 14f else 7f, smooth(400f), label = "thickness")
    Column(
        modifier.fillMaxWidth().onSizeChanged { width = it.width.toFloat().coerceAtLeast(1f) }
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
                    onDragStart = { scrubbing = position },
                    onDragEnd = { scrubbing?.let { Player.seek(it.toDouble()) }; scrubbing = null },
                    onDragCancel = { scrubbing = null },
                ) { _, amount -> scrubbing = ((scrubbing ?: position) + amount / width * duration).coerceIn(0f, duration) }
            }
            .pointerInput(duration) {
                detectTapGestures { if (duration > 0) Player.seek((it.x / width * duration).toDouble()) }
            },
    ) {
        Box(Modifier.fillMaxWidth().height(22.dp), contentAlignment = Alignment.CenterStart) {
            Box(Modifier.fillMaxWidth().height(thickness.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.24f))) {
                Box(Modifier.fillMaxWidth(fraction).height(thickness.dp).background(Color.White.copy(alpha = if (scrubbing != null) 1f else 0.78f)))
            }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(clock(shown), color = Color.White.copy(alpha = 0.55f), fontSize = 12.sp, fontWeight = FontWeight.Medium)
            Text("-" + clock((duration - shown).coerceAtLeast(0f)), color = Color.White.copy(alpha = 0.55f), fontSize = 12.sp, fontWeight = FontWeight.Medium)
        }
    }
}

private fun clock(seconds: Float): String = "%d:%02d".format(seconds.toInt() / 60, seconds.toInt() % 60)
