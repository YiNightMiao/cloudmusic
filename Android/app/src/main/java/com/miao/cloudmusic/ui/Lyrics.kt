package com.miao.cloudmusic.ui

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.miao.cloudmusic.data.LyricLine
import com.miao.cloudmusic.data.VocalPart
import com.miao.cloudmusic.playback.Player
import kotlinx.coroutines.delay
import kotlin.math.abs
import kotlin.math.min

private val lyricStyle = TextStyle(fontSize = 30.sp, lineHeight = 36.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.4).sp)
private val lift = CubicBezierEasing(0.2f, 0f, 0.2f, 1f)

@Composable
fun LyricsView(lines: List<LyricLine>, modifier: Modifier = Modifier) {
    val state = rememberLazyListState()
    var active by remember(lines) { mutableIntStateOf(-1) }
    var frame by remember { mutableLongStateOf(0L) }
    val dragged by state.interactionSource.collectIsDraggedAsState()
    var browsing by remember { mutableStateOf(false) }

    // One clock for the whole view: the active line redraws from it without recomposing.
    LaunchedEffect(lines) {
        while (true) {
            withFrameNanos { frame = it }
            active = LyricLine.activeIndex(lines, Player.position) ?: -1
        }
    }
    LaunchedEffect(dragged) {
        if (dragged) browsing = true
        else {
            delay(3000)
            browsing = false
        }
    }
    LaunchedEffect(active, browsing) {
        if (browsing || active < 0) return@LaunchedEffect
        val visible = state.layoutInfo.visibleItemsInfo.firstOrNull { it.index == active }
        // A visible line glides to its place from wherever the list is now, so quick successive
        // lines continue one motion. A line that is off screen has no measured position yet.
        if (visible != null) state.animateScrollBy(visible.offset.toFloat(), smooth(90f))
        else state.animateScrollToItem(active)
    }

    Box(modifier) {
        val height = with(LocalDensity.current) { 520.dp }
        LazyColumn(
            Modifier.fillMaxSize().graphicsLayer { alpha = 0.99f }.drawWithContent {
                drawContent()
                // Lines dissolve at the top and bottom edges instead of being cut off.
                drawRect(
                    Brush.verticalGradient(0f to Color.Transparent, 0.12f to Color.Black, 0.8f to Color.Black, 1f to Color.Transparent),
                    blendMode = androidx.compose.ui.graphics.BlendMode.DstIn,
                )
            },
            state = state,
            contentPadding = PaddingValues(top = 96.dp, bottom = height),
        ) {
            itemsIndexed(lines, key = { index, line -> "$index-${line.time}" }) { index, line ->
                val distance = if (active < 0) 1 else abs(index - active)
                val current = index == active
                val blur by animateFloatAsState(if (browsing || current) 0f else min(distance * 1.6f, 7f), smooth(120f), label = "blur")
                val alpha by animateFloatAsState(
                    if (current) 1f else if (browsing) 0.5f else (0.42f - distance * 0.06f).coerceAtLeast(0.14f),
                    smooth(120f), label = "alpha",
                )
                val scale by animateFloatAsState(if (current) 1f else 0.94f, smooth(140f), label = "scale")
                val right = line.vocalPart == VocalPart.Second
                val next = lines.getOrNull(index + 1)?.time ?: (line.time + 5.0)
                Column(
                    Modifier.fillMaxWidth()
                        .pressable({ Player.seek(line.time); browsing = false }, 0.98f)
                        .padding(horizontal = 28.dp, vertical = 11.dp)
                        .graphicsLayer {
                            scaleX = scale; scaleY = scale; this.alpha = if (current) 1f else alpha
                            transformOrigin = TransformOrigin(if (right) 1f else 0f, 0.5f)
                        }
                        .then(if (blur > 0.3f) Modifier.blur(blur.dp) else Modifier),
                    horizontalAlignment = if (right) Alignment.End else Alignment.Start,
                ) {
                    val align = if (right) TextAlign.End else TextAlign.Start
                    if (current) KaraokeText(line, next, align) { frame; Player.position }
                    else Text(line.text, color = Color.White, style = lyricStyle, textAlign = align)
                    line.translation?.let {
                        Text(
                            it, Modifier.padding(top = 4.dp), color = Color.White.copy(alpha = if (current) 0.6f else 1f),
                            fontSize = 17.sp, lineHeight = 22.sp, fontWeight = FontWeight.Medium, textAlign = align,
                        )
                    }
                }
            }
        }
    }
}

/**
 * The line being sung. Each word brightens from left to right over its own duration and rises a
 * little as it does; between words the sweep waits, following the singer.
 */
@Composable
private fun KaraokeText(line: LyricLine, nextTime: Double, align: TextAlign, time: () -> Double) {
    var layout by remember(line) { mutableStateOf<TextLayoutResult?>(null) }
    val segments = remember(line, nextTime) { line.segments((nextTime - line.time).coerceIn(0.6, 12.0)) }
    val rise = with(LocalDensity.current) { 2.5.dp.toPx() }
    val feather = with(LocalDensity.current) { 14.dp.toPx() }
    Text(
        line.text, color = Color.Transparent, style = lyricStyle, textAlign = align,
        onTextLayout = { layout = it },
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
                // Long notes rise slowly with the sweep; short words settle with a lighter lift.
                val weight = (segment.duration / 0.5).toFloat().coerceIn(0.45f, 1f)
                val raised = -rise * weight * lift.transform(progress)
                val boxes = boxes(measured, start, end)
                val total = boxes.sumOf { it.width.toDouble() }.toFloat().coerceAtLeast(1f)
                var covered = 0f
                for (box in boxes) {
                    val local = ((progress * total - covered) / box.width.coerceAtLeast(1f)).coerceIn(0f, 1f)
                    covered += box.width
                    val edge = box.left + box.width * local
                    val brush = when {
                        local <= 0f -> Brush.linearGradient(listOf(DIM, DIM))
                        local >= 1f -> Brush.linearGradient(listOf(Color.White, Color.White))
                        else -> Brush.horizontalGradient(
                            0f to Color.White, 0.5f to Color.White, 1f to DIM,
                            startX = edge - feather, endX = edge + feather,
                        )
                    }
                    translate(top = raised) {
                        clipRect(box.left, box.top - rise, box.right, box.bottom + rise) { drawText(measured, brush) }
                    }
                }
            }
        },
    )
}

private val DIM = Color.White.copy(alpha = 0.32f)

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
