package com.miao.cloudmusic.ui

import androidx.compose.animation.core.spring
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

val Accent = Color(0xFFFA2D48)

/** The spring Apple uses for sheets and most interface motion: quick to start, no visible bounce. */
fun <T> smooth(stiffness: Float = 220f) = spring<T>(dampingRatio = 0.86f, stiffness = stiffness)

/** A spring that settles in about [seconds] without overshooting, like SwiftUI's `spring(duration:bounce: 0)`. */
fun <T> settle(seconds: Float = 0.5f) = spring<T>(dampingRatio = 1f, stiffness = (2 * Math.PI / seconds).let { (it * it).toFloat() })

/** The springy motion of liquid glass: it overshoots and wobbles once before coming to rest. */
fun <T> jelly(stiffness: Float = 420f) = spring<T>(dampingRatio = 0.5f, stiffness = stiffness)

@Composable
fun CloudMusicTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    MaterialTheme(
        colorScheme = if (dark) {
            darkColorScheme(
                primary = Accent, background = Color.Black, surface = Color.Black,
                surfaceVariant = Color(0xFF1C1C1E), onSurfaceVariant = Color(0xFF8E8E93),
            )
        } else {
            lightColorScheme(
                primary = Accent, background = Color.White, surface = Color.White,
                surfaceVariant = Color(0xFFF2F2F7), onSurfaceVariant = Color(0xFF8A8A8E),
            )
        },
        content = content,
    )
}
