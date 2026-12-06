package com.miao.cloudmusic.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.kyant.backdrop.backdrops.LayerBackdrop
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import com.miao.cloudmusic.data.Playlist
import com.miao.cloudmusic.data.Song
import com.miao.cloudmusic.playback.Player
import kotlinx.coroutines.launch

private val tabs = listOf("主页" to Icons.Rounded.Home, "资料库" to Icons.Rounded.LibraryMusic, "搜索" to Icons.Rounded.Search)

@Composable
fun App() {
    CloudMusicTheme {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            BoxWithConstraints(Modifier.fillMaxSize()) {
                val backdrop = rememberLayerBackdrop()
                var tab by rememberSaveable { mutableIntStateOf(0) }
                var opened by remember { mutableStateOf<Playlist?>(null) }
                val song = Player.song
                val height = with(LocalDensity.current) { maxHeight.toPx() }
                // 0 is the mini player, 1 the full-screen player; a drag moves between them.
                val expansion = remember { Animatable(0f) }
                val scope = rememberCoroutineScope()
                fun settle(target: Float, velocity: Float = 0f) {
                    scope.launch { expansion.animateTo(target, smooth(240f), -velocity / height) }
                }
                val bottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
                val padding = PaddingValues(bottom = bottom + if (song != null) 148.dp else 84.dp)

                BackHandler(expansion.targetValue > 0.5f || opened != null) {
                    if (expansion.targetValue > 0.5f) settle(0f) else opened = null
                }

                // Everything in this box is what the glass bars refract.
                Box(
                    Modifier.fillMaxSize().layerBackdrop(backdrop).graphicsLayer {
                        // The page sinks back a little as the player rises over it.
                        val scale = 1f - 0.06f * expansion.value
                        scaleX = scale; scaleY = scale
                    }.background(MaterialTheme.colorScheme.background)
                ) {
                    AnimatedContent(
                        tab to opened, label = "page",
                        transitionSpec = {
                            val push = targetState.second != null && initialState.second == null
                            val pop = targetState.second == null && initialState.second != null
                            when {
                                push -> slideInHorizontally(smooth(260f)) { it } togetherWith slideOutHorizontally(smooth(260f)) { -it / 4 } + fadeOut()
                                pop -> slideInHorizontally(smooth(260f)) { -it / 4 } + fadeIn() togetherWith slideOutHorizontally(smooth(260f)) { it }
                                else -> fadeIn(tween(180)) togetherWith fadeOut(tween(120))
                            }
                        },
                    ) { (index, playlist) ->
                        Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
                            when {
                                playlist != null -> PlaylistScreen(playlist, padding) { opened = null }
                                index == 0 -> HomeScreen(padding) { opened = it }
                                index == 1 -> LibraryScreen(padding) { opened = it }
                                else -> SearchScreen(padding)
                            }
                        }
                    }
                }

                Column(
                    Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(horizontal = 16.dp, vertical = 8.dp)
                        .graphicsLayer {
                            alpha = (1f - expansion.value * 3f).coerceIn(0f, 1f)
                            translationY = expansion.value * 60.dp.toPx()
                        },
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    AnimatedVisibility(
                        song != null,
                        enter = slideInVertically(smooth(260f)) { it } + fadeIn(),
                        exit = slideOutVertically(smooth(260f)) { it } + fadeOut(),
                    ) {
                        (song ?: Player.queue.firstOrNull())?.let { current ->
                            MiniPlayer(
                                current, backdrop,
                                Modifier.draggable(
                                    rememberDraggableState { delta -> scope.launch { expansion.snapTo((expansion.value - delta / height).coerceIn(0f, 1f)) } },
                                    Orientation.Vertical,
                                    onDragStopped = { velocity -> settle(if (velocity < -400f || expansion.value > 0.3f) 1f else 0f, velocity) },
                                ).pressable({ settle(1f) }, 0.98f),
                            )
                        }
                    }
                    TabBar(tab, backdrop) { tab = it; opened = null }
                }

                if (song != null && expansion.value > 0.001f) {
                    NowPlaying(
                        song,
                        Modifier.fillMaxSize()
                            .graphicsLayer {
                                translationY = (1f - expansion.value) * height
                                val corner = 38.dp.toPx() * (1f - expansion.value).coerceIn(0f, 1f).let { if (expansion.value >= 1f) 0f else 1f }
                                shape = androidx.compose.foundation.shape.RoundedCornerShape(topStart = corner, topEnd = corner)
                                clip = true
                            }
                            .draggable(
                                rememberDraggableState { delta -> scope.launch { expansion.snapTo((expansion.value - delta / height).coerceIn(0f, 1f)) } },
                                Orientation.Vertical,
                                onDragStopped = { velocity -> settle(if (velocity > 900f || expansion.value < 0.72f) 0f else 1f, velocity) },
                            ),
                    )
                }

                Player.error?.let { message ->
                    LaunchedEffect(message) {
                        kotlinx.coroutines.delay(4000)
                        Player.error = null
                    }
                    Text(
                        message, Modifier.align(Alignment.TopCenter).padding(top = 56.dp, start = 24.dp, end = 24.dp)
                            .clip(CircleShape).glass(backdrop, CircleShape).padding(horizontal = 18.dp, vertical = 10.dp),
                        fontSize = 14.sp,
                    )
                }
            }
        }
    }
}

@Composable
private fun MiniPlayer(song: Song, backdrop: LayerBackdrop, modifier: Modifier = Modifier) {
    Row(
        modifier.fillMaxWidth().height(56.dp).clip(CircleShape).glass(backdrop, CircleShape).padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Crossfade(song.artwork, label = "mini artwork") { Artwork(it, Modifier.size(38.dp), corner = 19.dp, pixels = 150) }
        Spacer(Modifier.width(10.dp))
        Text(song.name, Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Box(Modifier.size(44.dp).pressable({ Player.toggle() }, 0.8f), contentAlignment = Alignment.Center) {
            Crossfade(Player.isPlaying, animationSpec = tween(140), label = "mini play") { playing ->
                Icon(if (playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (playing) "暂停" else "播放", Modifier.size(30.dp))
            }
        }
        Box(Modifier.size(44.dp).pressable({ Player.next() }, 0.8f), contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.FastForward, "下一首", Modifier.size(28.dp))
        }
    }
}

@Composable
private fun TabBar(selected: Int, backdrop: LayerBackdrop, onSelect: (Int) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxWidth().height(62.dp).clip(CircleShape).glass(backdrop, CircleShape).padding(4.dp)) {
        val width = maxWidth / tabs.size
        // The highlight slides between tabs with a little overshoot, like a drop of liquid.
        val offset by animateDpAsState(width * selected, androidx.compose.animation.core.spring(0.7f, 260f), label = "tab")
        Box(
            Modifier.offset(x = offset).width(width).height(54.dp).clip(CircleShape)
                .background(MaterialTheme.colorScheme.onBackground.copy(alpha = 0.1f))
        )
        Row(Modifier.fillMaxSize()) {
            tabs.forEachIndexed { index, (title, icon) ->
                val tint = if (index == selected) Accent else MaterialTheme.colorScheme.onBackground.copy(alpha = 0.8f)
                Column(
                    Modifier.weight(1f).height(54.dp).pressable({ onSelect(index) }, 0.9f),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                ) {
                    Icon(icon, null, Modifier.size(24.dp), tint = tint)
                    Text(title, color = tint, fontSize = 10.sp, fontWeight = FontWeight.Medium, lineHeight = 12.sp)
                }
            }
        }
    }
}
