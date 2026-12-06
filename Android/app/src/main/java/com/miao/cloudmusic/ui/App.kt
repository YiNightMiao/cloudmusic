package com.miao.cloudmusic.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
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
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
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
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.GridView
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
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.lerp
import androidx.compose.ui.unit.sp
import com.kyant.backdrop.backdrops.LayerBackdrop
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import com.miao.cloudmusic.data.Library
import com.miao.cloudmusic.data.Playlist
import com.miao.cloudmusic.data.Song
import com.miao.cloudmusic.playback.Player
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.roundToInt

private val tabs = listOf("主页" to Icons.Rounded.Home, "发现" to Icons.Rounded.GridView, "资料库" to Icons.Rounded.LibraryMusic)
private const val SEARCH = 3
private val BAR = 62.dp
private val MINI = 52.dp
private val GAP = 8.dp
private val MARGIN = 20.dp

private sealed interface Route {
    data class Detail(val playlist: Playlist) : Route
    data class Category(val saved: Boolean) : Route
}

@Composable
fun App() {
    CloudMusicTheme {
        Surface(Modifier.fillMaxSize(), color = Color.Black) {
            BoxWithConstraints(Modifier.fillMaxSize()) {
                val backdrop = rememberLayerBackdrop()
                var tab by rememberSaveable { mutableIntStateOf(0) }
                val stacks = remember { List(4) { mutableStateListOf<Route>() } }
                var settings by rememberSaveable { mutableStateOf(false) }
                var minimized by remember { mutableStateOf(false) }
                val song = Player.song
                val density = LocalDensity.current
                val height = with(density) { maxHeight.toPx() }
                val bottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + 10.dp
                // 0 is the mini player, 1 the full-screen player; a drag moves between them.
                val expansion = remember { Animatable(0f) }
                val scope = rememberCoroutineScope()
                val travel = maxOf(with(density) { 220.dp.toPx() }, height * 0.9f)
                fun drag(delta: Float) {
                    scope.launch { expansion.snapTo((expansion.value - delta / travel).coerceIn(0f, 1f)) }
                }
                fun release(velocity: Float) {
                    // Where the gesture would coast to decides whether the player opens or closes.
                    val speed = (-velocity / travel).coerceIn(-2.6f, 2.6f)
                    val open = expansion.value + speed * 0.22f > 0.5f
                    scope.launch { expansion.animateTo(if (open) 1f else 0f, settle(if (open) 0.52f else 0.45f), speed) }
                }
                fun settle(open: Boolean) {
                    scope.launch { expansion.animateTo(if (open) 1f else 0f, settle(0.5f)) }
                }
                val stack = stacks[tab]
                LaunchedEffect(song == null) { if (song == null) expansion.snapTo(0f) }
                // Pages opened from one account's library must not outlive that account.
                val account = Library.api
                LaunchedEffect(account) { stacks[2].clear() }
                BackHandler(expansion.targetValue > 0.5f || settings || stack.isNotEmpty() || minimized) {
                    when {
                        expansion.targetValue > 0.5f -> settle(false)
                        settings -> settings = false
                        stack.isNotEmpty() -> stack.removeAt(stack.lastIndex)
                        else -> minimized = false
                    }
                }
                // Scrolling down tucks the tab bar away; scrolling back up brings it out again.
                val scrolling = remember {
                    object : NestedScrollConnection {
                        override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                            if (available.y < -6f) minimized = true else if (available.y > 6f) minimized = false
                            return Offset.Zero
                        }
                    }
                }
                val padding = PaddingValues(bottom = bottom + BAR + GAP + if (song != null) MINI + GAP else 0.dp)

                // Everything in this box is what the glass bars refract.
                Box(
                    Modifier.fillMaxSize().layerBackdrop(backdrop).nestedScroll(scrolling)
                        .graphicsLayer {
                            // The page sinks back and darkens as the player rises over it.
                            val phase = expansion.value
                            val scale = 1f - 0.065f * phase
                            scaleX = scale; scaleY = scale
                            shape = RoundedCornerShape(40.dp * (phase * 4).coerceAtMost(1f))
                            clip = true
                        }
                        .drawWithContent {
                            drawContent()
                            drawRect(Color.Black.copy(alpha = 0.32f * expansion.value))
                        }
                        .background(MaterialTheme.colorScheme.background)
                ) {
                    AnimatedContent(
                        tab to stack.lastOrNull(), label = "page",
                        transitionSpec = {
                            val push = targetState.first == initialState.first
                            val forward = if (targetState.second == null) -1 else 1
                            if (!push) fadeIn(tween(220)) togetherWith fadeOut(tween(140))
                            else (slideInHorizontally(settle(0.42f)) { it * forward } + fadeIn(tween(200))) togetherWith
                                (slideOutHorizontally(settle(0.42f)) { -it * forward / 3 } + fadeOut(tween(200)))
                        },
                    ) { (page, route) ->
                        val open: (Playlist) -> Unit = { stacks[page].add(Route.Detail(it)) }
                        val back = { stacks[page].removeLastOrNull(); Unit }
                        when {
                            route is Route.Detail -> PlaylistScreen(route.playlist, padding, back)
                            route is Route.Category -> CategoryScreen(route.saved, padding, back, open)
                            page == 0 -> HomeScreen(padding, { settings = true }, open)
                            page == 1 -> DiscoverScreen(padding, { settings = true }, open)
                            page == 2 -> LibraryScreen(padding, { settings = true }, { stacks[2].add(Route.Category(it)) }, open)
                            else -> SearchScreen(padding) { settings = true }
                        }
                    }
                    AnimatedVisibility(
                        settings, enter = slideInVertically(settle(0.5f)) { it }, exit = slideOutVertically(settle(0.45f)) { it },
                    ) { SettingsSheet { settings = false } }
                }

                // How far the tab bar has tucked itself away: 0 shows every tab, 1 only the current one.
                val tucked by animateFloatAsState(if (minimized) 1f else 0f, jelly(210f), label = "tucked")
                val inner = maxWidth - MARGIN * 2
                val fold = tucked.coerceIn(0f, 1f)
                val chrome = Modifier.graphicsLayer { alpha = 1f - (expansion.value / 0.18f).coerceIn(0f, 1f) }
                if (!settings) {
                    Box(chrome.align(Alignment.BottomStart).padding(start = MARGIN, bottom = bottom)) {
                        TabBar(tab, backdrop, lerp(inner - BAR - GAP, BAR, tucked), fold, { if (minimized) minimized = false else tab = it })
                    }
                    Box(chrome.align(Alignment.BottomEnd).padding(end = MARGIN, bottom = bottom)) {
                        val motion = rememberGlassMotion()
                        Box(
                            Modifier.size(BAR).glassTouch(motion).glass(backdrop, CircleShape, motion).pressable({ tab = SEARCH }, 1f, "搜索"),
                            contentAlignment = Alignment.Center,
                        ) { Icon(Icons.Rounded.Search, null, Modifier.size(26.dp), tint = if (tab == SEARCH) Accent else MaterialTheme.colorScheme.onBackground) }
                    }
                    if (song != null) {
                        // Tucked away, the mini player drops into the row between the two buttons.
                        Box(
                            chrome.align(Alignment.BottomStart)
                                .padding(start = MARGIN + lerp(0.dp, BAR + GAP, tucked), bottom = bottom + lerp(BAR + GAP, (BAR - MINI) / 2, tucked))
                        ) {
                            MiniPlayer(
                                song, backdrop, lerp(inner, inner - (BAR + GAP) * 2, tucked), fold,
                                Modifier.pressable({ settle(true) }, 1f, "展开播放器").draggable(
                                    rememberDraggableState { drag(it) }, Orientation.Vertical, onDragStopped = { release(it) },
                                ),
                            )
                        }
                    }
                }

                // Collapsed, the player is not there at all, so it cannot take touches meant for the bars.
                val presented by remember { derivedStateOf { expansion.value > 0f } }
                if (song != null && presented) {
                    val miniTop = height - with(density) { (bottom + BAR + GAP + MINI).toPx() }
                    NowPlaying(
                        song,
                        Modifier.fillMaxSize()
                            .graphicsLayer {
                                val phase = expansion.value
                                translationY = (1f - phase) * miniTop
                                alpha = (phase / 0.18f).coerceIn(0f, 1f)
                                // The card is as round as the mini player at first, then as the screen.
                                val rounding = (phase / 0.4f).coerceAtMost(1f).let { it * it * (3 - 2 * it) }
                                val square = ((phase - 0.9f) / 0.1f).coerceIn(0f, 1f)
                                shape = RoundedCornerShape((15.dp + 23.dp * rounding) * (1f - square))
                                clip = true
                            }
                            .draggable(rememberDraggableState { drag(it) }, Orientation.Vertical, onDragStopped = { release(it) }),
                        PlayerPull(::drag, ::release),
                    )
                }

                Player.error?.let { message ->
                    LaunchedEffect(message) {
                        kotlinx.coroutines.delay(4000)
                        Player.error = null
                    }
                    Text(
                        message, Modifier.align(Alignment.TopCenter).padding(top = 56.dp, start = 24.dp, end = 24.dp)
                            .glass(backdrop, CircleShape).padding(horizontal = 18.dp, vertical = 10.dp),
                        fontSize = 14.sp,
                    )
                }
            }
        }
    }
}

@Composable
private fun MiniPlayer(song: Song, backdrop: LayerBackdrop, width: Dp, fold: Float, modifier: Modifier = Modifier) {
    val motion = rememberGlassMotion()
    Row(
        Modifier.width(width).height(MINI).glassTouch(motion).glass(backdrop, CircleShape, motion).then(modifier).padding(start = 9.dp, end = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Crossfade(song.artwork, label = "mini artwork") { Artwork(it, Modifier.size(34.dp), corner = 7.dp, pixels = 160) }
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            Text(song.name, fontSize = 15.sp, lineHeight = 18.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (fold < 0.5f) Text(
                Player.error ?: song.artistName, fontSize = 12.sp, lineHeight = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Box(Modifier.size(42.dp).pressable({ Player.toggle() }, 0.78f), contentAlignment = Alignment.Center) {
            Crossfade(Player.isPlaying, animationSpec = tween(140), label = "mini play") { playing ->
                Icon(if (playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (playing) "暂停" else "播放", Modifier.size(28.dp))
            }
        }
        if (fold < 0.5f) Box(Modifier.size(42.dp).pressable({ Player.next() }, 0.78f), contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.FastForward, "下一首", Modifier.size(26.dp))
        }
    }
}

/**
 * The floating tab bar. A bubble of glass sits under the current tab; it follows a finger dragged
 * along the bar, stretching as it moves, and springs into the tab where it is let go.
 */
@Composable
private fun TabBar(selected: Int, backdrop: LayerBackdrop, width: Dp, fold: Float, onSelect: (Int) -> Unit) {
    val motion = rememberGlassMotion()
    val scope = rememberCoroutineScope()
    val shown = selected.coerceAtMost(tabs.lastIndex)
    // The bubble's place, in tabs from the left.
    val bubble = remember { Animatable(shown.toFloat()) }
    val held = remember { Animatable(0f) }
    // The gesture below outlives recompositions, so it reads the latest tab and callback from here.
    val current by rememberUpdatedState(selected)
    val select by rememberUpdatedState(onSelect)
    val marked by animateFloatAsState(if (selected < tabs.size) 1f else 0f, tween(180), label = "marked")
    LaunchedEffect(selected) { if (selected < tabs.size) bubble.animateTo(selected.toFloat(), jelly(300f)) }
    Box(
        Modifier.width(width).height(BAR).glassTouch(motion).glass(backdrop, CircleShape, motion)
            .pointerInput(fold > 0.5f) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    val cell = size.width / tabs.size.toFloat()
                    fun place(x: Float) = (x / cell - 0.5f).coerceIn(0f, tabs.lastIndex.toFloat())
                    if (fold > 0.5f) {
                        if (waitForUpOrCancel()) select(current)
                        return@awaitEachGesture
                    }
                    scope.launch { held.animateTo(1f, jelly(500f)) }
                    scope.launch { bubble.animateTo(place(down.position.x), smooth(700f)) }
                    var last = down.position.x
                    while (true) {
                        val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                        last = change.position.x
                        if (!change.pressed) break
                        if (abs(last - down.position.x) > viewConfiguration.touchSlop) scope.launch { bubble.snapTo(place(last)) }
                    }
                    val target = place(last).roundToInt()
                    scope.launch { held.animateTo(0f, jelly(260f)) }
                    scope.launch { bubble.animateTo(target.toFloat(), jelly(300f)) }
                    select(target)
                }
            }
            .padding(4.dp),
    ) {
        // Touches are mapped to tabs from the left edge, so the tabs keep that order in every locale.
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) { BoxWithConstraints(Modifier.fillMaxSize()) {
            val cell = maxWidth / tabs.size
            Box(
                Modifier.offset { androidx.compose.ui.unit.IntOffset((cell.toPx() * bubble.value * (1f - fold)).roundToInt(), 0) }
                    .width(lerp(cell, maxWidth, fold)).height(BAR - 8.dp)
                    .graphicsLayer {
                        // Moving fast, the bubble stretches along its path and thins across it.
                        val speed = (abs(bubble.velocity) * 0.09f).coerceAtMost(0.28f)
                        scaleX = 1f + speed + 0.1f * held.value
                        scaleY = 1f - speed * 0.5f + 0.14f * held.value
                        // Search is not one of the bar's tabs, so nothing here is selected then.
                        alpha = (1f - fold) * marked
                    }
                    .clip(CircleShape).background(MaterialTheme.colorScheme.onBackground.copy(alpha = 0.11f))
            )
            Row(Modifier.fillMaxSize().graphicsLayer { alpha = 1f - fold * 2f }) {
                tabs.forEachIndexed { index, (title, icon) ->
                    val tint = if (index == selected) Accent else MaterialTheme.colorScheme.onBackground.copy(alpha = 0.86f)
                    Column(
                        // The bar picks tabs from raw touches, which a screen reader does not send.
                        Modifier.weight(1f).height(BAR - 8.dp).semantics(mergeDescendants = true) {
                            role = Role.Tab
                            this.selected = index == selected
                            onClick { onSelect(index); true }
                        },
                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                    ) {
                        Icon(icon, null, Modifier.size(25.dp), tint = tint)
                        Text(title, color = tint, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, lineHeight = 12.sp, maxLines = 1, softWrap = false)
                    }
                }
            }
            Icon(
                tabs[shown].second, null,
                Modifier.align(Alignment.Center).size(26.dp).graphicsLayer { alpha = (fold * 2f - 1f).coerceIn(0f, 1f) },
                tint = if (selected < tabs.size) Accent else MaterialTheme.colorScheme.onBackground,
            )
        } }
    }
}

private suspend fun androidx.compose.ui.input.pointer.AwaitPointerEventScope.waitForUpOrCancel(): Boolean {
    while (true) {
        val change = awaitPointerEvent().changes.firstOrNull() ?: return false
        if (!change.pressed) return true
    }
}
