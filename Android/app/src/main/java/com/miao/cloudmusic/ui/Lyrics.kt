package com.miao.cloudmusic.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.AnimationState
import androidx.compose.animation.core.animateDecay
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.exponentialDecay
import androidx.compose.animation.core.tween
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.miao.cloudmusic.data.LyricLine
import com.miao.cloudmusic.data.VocalPart
import com.miao.cloudmusic.playback.Player
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs

private val lyricStyle = TextStyle(fontSize = 30.sp, lineHeight = 36.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.6).sp)
private val DIM = Color.White.copy(alpha = 0.34f)

/** Lets a downward drag that starts at the top of the lyrics pull the whole player down instead. */
class PlayerPull(val drag: (Float) -> Unit, val release: (Float) -> Unit)

/**
 * Synced lyrics. The line being sung rests near the top; when it changes every line glides up from
 * wherever it is, each a moment after the one above, so the column moves like something soft.
 */
@Composable
fun LyricsView(
    lines: List<LyricLine>,
    showTranslation: Boolean,
    modifier: Modifier = Modifier,
    pull: PlayerPull? = null,
    /** Returns false when the tap should not seek, e.g. when it only brought the controls back. */
    onTap: () -> Boolean = { true },
) {
    var active by remember(lines) { mutableIntStateOf(LyricLine.activeIndex(lines, Player.position) ?: -1) }
    var frame by remember { mutableLongStateOf(0L) }
    // Top edge of every line in the unscrolled column, measured during layout.
    val tops = remember(lines) { FloatArray(lines.size) }
    var measured by remember(lines) { mutableIntStateOf(0) }
    var manual by remember(lines) { mutableStateOf<Float?>(null) }
    var pulling by remember { mutableStateOf(false) }
    var resume by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current

    // One clock for the whole view: the sung line redraws from it without recomposing.
    LaunchedEffect(lines) {
        while (true) {
            withFrameNanos { frame = it }
            active = LyricLine.activeIndex(lines, Player.position) ?: -1
        }
    }
    LaunchedEffect(resume) {
        if (manual == null) return@LaunchedEffect
        delay(3000)
        manual = null
    }

    BoxWithConstraints(modifier.clipToBounds()) {
        val height = constraints.maxHeight.toFloat()
        val anchor = height * 0.16f
        val introHeight = with(density) { 46.dp.toPx() }
        val target = when {
            measured == 0 || lines.isEmpty() -> 0f
            active < 0 -> tops[0] - anchor - introHeight
            else -> tops[active] - anchor
        }
        val lowest = tops.firstOrNull()?.minus(anchor + introHeight) ?: 0f
        val highest = (tops.lastOrNull() ?: 0f) - anchor
        val browsing = manual != null

        Layout(
            content = {
                lines.forEachIndexed { index, line ->
                    LyricRow(
                        line = line, next = lines.getOrNull(index + 1)?.time ?: (line.time + 5.0),
                        distance = if (active < 0) index + 1 else abs(index - active),
                        delay = if (index > active) (index - active).coerceAtMost(7) * 45L else 0L,
                        target = target, ready = measured > 0, manual = { manual }, browsing = browsing,
                        showTranslation = showTranslation, top = { tops[index] }, viewport = height,
                        time = { frame; Player.position },
                        onTap = {
                            if (onTap()) {
                                Player.seek(line.time)
                                manual = null
                            }
                        },
                    )
                }
            },
            modifier = Modifier
                .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                .drawWithContent {
                    drawContent()
                    // Lines dissolve at the top and bottom edges instead of being cut off.
                    val top = 28.dp.toPx() / size.height
                    val bottom = 1f - 56.dp.toPx() / size.height
                    drawRect(
                        Brush.verticalGradient(0f to Color.Transparent, top to Color.Black, bottom to Color.Black, 1f to Color.Transparent),
                        blendMode = BlendMode.DstIn,
                    )
                }
                .draggable(
                    rememberDraggableState { delta ->
                        val current = manual ?: target
                        if (pulling || (pull != null && delta > 0 && current <= lowest + 1f)) {
                            pulling = true
                            pull?.drag(delta)
                        } else {
                            manual = (current - delta).coerceIn(lowest, highest)
                        }
                    },
                    Orientation.Vertical,
                    onDragStarted = { resume++ },
                    onDragStopped = { velocity ->
                        if (pulling) {
                            pulling = false
                            pull?.release(velocity)
                        } else {
                            scope.launch {
                                AnimationState(manual ?: target, -velocity).animateDecay(exponentialDecay(1.6f)) {
                                    if (manual != null) manual = value.coerceIn(lowest, highest)
                                }
                            }
                        }
                        resume++
                    },
                ),
        ) { measurables, constraints ->
            val gap = 2.dp.roundToPx()
            val placeables = measurables.map { it.measure(Constraints(maxWidth = constraints.maxWidth)) }
            var y = 0
            var changed = measured == 0
            placeables.forEachIndexed { index, placeable ->
                if (tops[index] != y.toFloat()) changed = true
                tops[index] = y.toFloat()
                y += placeable.height + gap
            }
            if (changed) measured++
            layout(constraints.maxWidth, constraints.maxHeight) {
                placeables.forEachIndexed { index, placeable -> placeable.place(0, tops[index].toInt()) }
            }
        }

        if (lines.isNotEmpty() && lines[0].time > 3.0 && active < 0 && !browsing) {
            IntroDots(lines[0].time, Modifier.padding(start = 24.dp).graphicsLayer { translationY = anchor }) { frame; Player.position }
        }
    }
}

@Composable
private fun LyricRow(
    line: LyricLine, next: Double, distance: Int, delay: Long, target: Float, ready: Boolean,
    manual: () -> Float?, browsing: Boolean, showTranslation: Boolean, top: () -> Float, viewport: Float,
    time: () -> Double, onTap: () -> Unit,
) {
    val scroll = remember { Animatable(target) }
    var placed by remember { mutableStateOf(false) }
    LaunchedEffect(target, browsing, ready) {
        when {
            // While a finger scrolls the lyrics every line follows it exactly.
            browsing -> snapshotFlow(manual).collect { it?.let { value -> scroll.snapTo(value) } }
            !ready -> Unit
            !placed || distance > 12 -> {
                scroll.snapTo(target)
                placed = true
            }
            else -> {
                delay(delay)
                // Starting from the current position and speed makes quick successive lines one motion.
                scroll.animateTo(target, settle(0.62f))
            }
        }
    }
    val current = distance == 0 && !browsing
    val blur by animateFloatAsState(
        when {
            browsing || current -> 0f
            distance == 1 -> 2.6f
            distance == 2 -> 3.8f
            else -> 4.8f
        }, tween(420), label = "blur",
    )
    val alpha by animateFloatAsState(
        when {
            current -> 1f
            browsing -> 0.5f
            distance == 1 -> 0.36f
            distance == 2 -> 0.28f
            else -> 0.22f
        }, tween(420), label = "alpha",
    )
    val scale by animateFloatAsState(if (distance == 0 || browsing) 1f else 0.97f, settle(0.5f), label = "scale")
    val right = line.vocalPart == VocalPart.Second
    val align = if (right) TextAlign.End else TextAlign.Start
    Column(
        Modifier
            .graphicsLayer {
                val y = top() - scroll.value
                translationY = -scroll.value
                // Lines far outside the view are not worth drawing.
                this.alpha = if (y < -viewport || y > viewport * 2) 0f else alpha
                scaleX = scale; scaleY = scale
                transformOrigin = TransformOrigin(if (right) 1f else 0f, 0.5f)
            }
            .pressable(onTap, 0.985f)
            .padding(horizontal = 24.dp, vertical = 9.dp)
            .then(if (blur > 0.2f) Modifier.blur(blur.dp) else Modifier),
        horizontalAlignment = if (right) Alignment.End else Alignment.Start,
    ) {
        if (current) KaraokeText(line, next, align, time)
        else Text(line.text, color = Color.White, style = lyricStyle, textAlign = align)
        if (showTranslation) line.translation?.let {
            Text(
                it, Modifier.padding(top = 3.dp), color = Color.White.copy(alpha = if (current) 0.6f else 1f),
                fontSize = 17.sp, lineHeight = 22.sp, fontWeight = FontWeight.SemiBold, textAlign = align,
            )
        }
    }
}

/** Three dots that fill in turn while the song plays its introduction. */
@Composable
private fun IntroDots(first: Double, modifier: Modifier = Modifier, time: () -> Double) {
    Box(
        modifier.drawWithContent {
            val progress = (time() / first).toFloat().coerceIn(0f, 1f)
            val radius = 5.dp.toPx()
            repeat(3) { index ->
                val filled = ((progress * 3f) - index).coerceIn(0f, 1f)
                drawCircle(Color.White.copy(alpha = 0.3f + 0.7f * filled), radius * (0.9f + 0.1f * filled), Offset(radius + index * radius * 3.4f, radius))
            }
        }.padding(horizontal = 28.dp, vertical = 5.dp)
    )
}

/**
 * The line being sung. Light sweeps through each word over the time it is sung, and the word rises
 * a little as it is reached; held notes rise slowly with the sweep. Between words the sweep waits.
 */
@Composable
private fun KaraokeText(line: LyricLine, nextTime: Double, align: TextAlign, time: () -> Double) {
    val measurer = rememberTextMeasurer()
    var layout by remember(line) { mutableStateOf<TextLayoutResult?>(null) }
    val segments = remember(line, nextTime) { line.segments((nextTime - line.time).coerceIn(0.6, 12.0)) }
    val rise = with(LocalDensity.current) { 3.dp.toPx() }
    val feather = with(LocalDensity.current) { 16.dp.toPx() }
    Text(
        line.text, color = Color.Transparent, style = lyricStyle, textAlign = align,
        // The invisible text only reserves the space. Its own layout carries the transparent colour
        // and draws nothing, so the visible glyphs come from a second layout of the same width.
        onTextLayout = {
            layout = measurer.measure(line.text, lyricStyle.copy(color = Color.White, textAlign = align), constraints = Constraints(maxWidth = it.size.width, minWidth = it.size.width))
        },
        modifier = Modifier.drawWithContent {
            val measured = layout ?: return@drawWithContent
            val now = time()
            val length = measured.layoutInput.text.length
            var offset = 0
            for (segment in segments) {
                val start = offset.coerceAtMost(length)
                val end = (offset + segment.text.length).coerceAtMost(length)
                offset = end
                if (start >= end) continue
                val progress = when {
                    now <= segment.start -> 0f
                    segment.duration <= 0 -> 1f
                    else -> ((now - segment.start) / segment.duration).toFloat().coerceAtMost(1f)
                }
                // A word starts to rise just before the light reaches it and eases into place, so
                // neighbouring words overlap into one wave. Quick words rise less than held ones.
                val lead = ((now - segment.start + 0.12) / (segment.duration + 0.3)).toFloat().coerceIn(0f, 1f)
                val eased = lead * lead * (3 - 2 * lead)
                val emphasis = (0.32f + 0.68f * (segment.duration / 0.6).toFloat()).coerceAtMost(1f)
                val raised = -rise * emphasis * eased
                val boxes = boxes(measured, start, end)
                val total = boxes.sumOf { it.width.toDouble() }.toFloat().coerceAtLeast(1f)
                var covered = 0f
                for (box in boxes) {
                    val local = ((progress * total - covered) / box.width.coerceAtLeast(1f)).coerceIn(0f, 1f)
                    covered += box.width
                    val edge = box.left + (box.width + feather) * local - feather / 2
                    val brush = when {
                        progress <= 0f -> Brush.linearGradient(listOf(DIM, DIM))
                        progress >= 1f && local >= 1f -> Brush.linearGradient(listOf(Color.White, Color.White))
                        else -> Brush.horizontalGradient(0f to Color.White, 1f to DIM, startX = edge - feather / 2, endX = edge + feather / 2)
                    }
                    translate(top = raised) {
                        clipRect(box.left, box.top - rise * 2, box.right, box.bottom + rise * 2) { drawText(measured, brush) }
                    }
                }
            }
        },
    )
}

/** The rectangle a run of characters occupies on each visual line it spans. */
private fun boxes(layout: TextLayoutResult, start: Int, end: Int): List<Rect> {
    val first = layout.getLineForOffset(start)
    val last = layout.getLineForOffset(end - 1)
    return (first..last).map { line ->
        val from = maxOf(start, layout.getLineStart(line))
        val to = minOf(end, layout.getLineEnd(line, visibleEnd = true))
        val left = layout.getHorizontalPosition(from, true)
        val right = if (to >= layout.getLineEnd(line, visibleEnd = true)) layout.getLineRight(line)
        else layout.getHorizontalPosition(to, true)
        Rect(Offset(minOf(left, right), layout.getLineTop(line)), Offset(maxOf(left, right), layout.getLineBottom(line)))
    }
}
