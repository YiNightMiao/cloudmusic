package com.miao.cloudmusic.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.backdrops.LayerBackdrop
import com.kyant.backdrop.drawBackdrop
import com.kyant.backdrop.effects.blur
import com.kyant.backdrop.effects.lens
import com.kyant.backdrop.effects.vibrancy

/**
 * Liquid glass: the content recorded in [backdrop] shows through this element, blurred slightly and
 * bent at the rim like a lens.
 */
@Composable
fun Modifier.glass(backdrop: LayerBackdrop, shape: Shape): Modifier {
    val tint = if (isSystemInDarkTheme()) Color(0xFF1C1C1E).copy(alpha = 0.55f) else Color.White.copy(alpha = 0.5f)
    return drawBackdrop(
        backdrop = backdrop,
        shape = { shape },
        effects = {
            vibrancy()
            blur(6.dp.toPx())
            lens(refractionHeight = 14.dp.toPx(), refractionAmount = 28.dp.toPx(), depthEffect = true)
        },
        onDrawSurface = { drawRect(tint) },
    )
}
