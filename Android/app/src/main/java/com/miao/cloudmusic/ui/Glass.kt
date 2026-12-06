package com.miao.cloudmusic.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.VectorConverter
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.backdrops.LayerBackdrop
import com.kyant.backdrop.drawBackdrop
import com.kyant.backdrop.effects.blur
import com.kyant.backdrop.effects.lens
import com.kyant.backdrop.effects.vibrancy
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.sign
import kotlin.math.sqrt

/**
 * How a piece of glass reacts to a finger. It swells where it is pressed, is pulled a little way
 * after a drag while stretching along it, and wobbles back into shape when let go.
 */
@Stable
class GlassMotion {
    val press = Animatable(0f)
    val pull = Animatable(Offset.Zero, Offset.VectorConverter)
    var touch = Offset.Unspecified
        private set

    internal fun down(scope: CoroutineScope, at: Offset) {
        touch = at
        scope.launch { press.animateTo(1f, jelly(520f)) }
    }

    internal fun move(scope: CoroutineScope, at: Offset, by: Offset) {
        touch = at
        // The further the glass is pulled the harder it resists, like something elastic.
        fun rubber(distance: Float) = sign(distance) * sqrt(abs(distance)) * 1.6f
        scope.launch { pull.snapTo(Offset(rubber(by.x), rubber(by.y))) }
    }

    internal fun up(scope: CoroutineScope) {
        scope.launch { press.animateTo(0f, jelly(300f)) }
        scope.launch { pull.animateTo(Offset.Zero, jelly(260f)) }
    }
}

@Composable
fun rememberGlassMotion() = remember { GlassMotion() }

/** Feeds touches to [motion] without taking them from the buttons inside the glass. */
@Composable
fun Modifier.glassTouch(motion: GlassMotion): Modifier {
    val scope = rememberCoroutineScope()
    return pointerInput(motion) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            motion.down(scope, down.position)
            while (true) {
                val change = awaitPointerEvent(PointerEventPass.Initial).changes.firstOrNull { it.id == down.id } ?: break
                if (!change.pressed) break
                motion.move(scope, change.position, change.position - down.position)
            }
            motion.up(scope)
        }
    }
}

/**
 * Liquid glass: the content recorded in [backdrop] shows through this element, blurred slightly and
 * bent at the rim like a lens. With a [motion] the whole lens deforms under the finger.
 */
@Composable
fun Modifier.glass(backdrop: LayerBackdrop, shape: Shape, motion: GlassMotion? = null): Modifier {
    val dark = isSystemInDarkTheme()
    val tint = if (dark) Color(0xFF1C1C1E).copy(alpha = 0.5f) else Color.White.copy(alpha = 0.45f)
    return drawBackdrop(
        backdrop = backdrop,
        shape = { shape },
        effects = {
            vibrancy()
            blur(5.dp.toPx())
            lens(refractionHeight = 16.dp.toPx(), refractionAmount = 34.dp.toPx(), depthEffect = true)
        },
        layerBlock = if (motion == null) null else ({
            val press = motion.press.value
            val pull = motion.pull.value
            // Stretching along the pull while thinning across it keeps the volume, as a droplet would.
            val stretchX = abs(pull.x) / size.width.coerceAtLeast(1f)
            val stretchY = abs(pull.y) / size.height.coerceAtLeast(1f)
            scaleX = 1f + 0.035f * press + stretchX - stretchY * 0.35f
            scaleY = 1f + 0.035f * press + stretchY - stretchX * 0.35f
            translationX = pull.x
            translationY = pull.y
        }),
        onDrawSurface = {
            drawRect(tint)
            val press = motion?.press?.value ?: 0f
            val touch = motion?.touch ?: Offset.Unspecified
            // Light gathers under the finger.
            if (press > 0.01f && touch != Offset.Unspecified) {
                val radius = size.maxDimension * 0.55f
                drawRect(
                    Brush.radialGradient(
                        listOf(Color.White.copy(alpha = 0.16f * press.coerceIn(0f, 1f)), Color.Transparent),
                        center = touch, radius = radius,
                    )
                )
            }
        },
    )
}
