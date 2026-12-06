package com.miao.cloudmusic.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.miao.cloudmusic.data.Playlist
import com.miao.cloudmusic.data.Song
import com.miao.cloudmusic.data.secureArtwork
import com.miao.cloudmusic.playback.Player

@Composable
fun Artwork(url: String?, modifier: Modifier = Modifier, corner: Dp = 8.dp, pixels: Int = 300) {
    Box(
        modifier.aspectRatio(1f).clip(RoundedCornerShape(corner)).background(MaterialTheme.colorScheme.surfaceVariant),
        contentAlignment = Alignment.Center,
    ) {
        Icon(Icons.Rounded.MusicNote, null, tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.5f))
        AsyncImage(
            model = secureArtwork(url, pixels), contentDescription = null,
            contentScale = ContentScale.Crop, modifier = Modifier.matchParentSize(),
        )
    }
}

/** Shrinks slightly while pressed, the way buttons and cards respond in Apple's apps. */
@Composable
fun Modifier.pressable(onClick: () -> Unit, pressedScale: Float = 0.96f): Modifier {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) pressedScale else 1f, smooth(600f), label = "press")
    return graphicsLayer { scaleX = scale; scaleY = scale }
        .clickable(interactionSource = source, indication = null, onClick = onClick)
}

@Composable
fun SongRow(song: Song, queue: List<Song>, modifier: Modifier = Modifier) {
    val current = Player.song?.id == song.id
    Row(
        modifier.fillMaxWidth().pressable({ Player.play(song, queue) }, 0.98f).padding(horizontal = 20.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Artwork(song.artwork, Modifier.size(48.dp), corner = 6.dp, pixels = 150)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(
                song.name, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                color = if (current) Accent else MaterialTheme.colorScheme.onBackground,
            )
            Text(
                song.artistName, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
fun PlaylistCard(playlist: Playlist, width: Dp, onOpen: () -> Unit) {
    Column(Modifier.width(width).pressable(onOpen), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Artwork(playlist.artwork, Modifier.fillMaxWidth(), corner = 10.dp, pixels = 400)
        Text(playlist.name, fontSize = 13.sp, lineHeight = 17.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
fun PlaylistRow(playlist: Playlist, onOpen: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().pressable(onOpen, 0.98f).padding(horizontal = 20.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Artwork(playlist.artwork, Modifier.size(60.dp), corner = 8.dp, pixels = 200)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(playlist.name, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            playlist.trackCount?.let {
                Text("$it 首", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
fun LargeTitle(text: String, modifier: Modifier = Modifier) {
    Text(text, modifier.padding(horizontal = 20.dp), fontSize = 34.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.3.sp)
}

@Composable
fun SectionTitle(text: String) {
    Text(text, Modifier.padding(start = 20.dp, end = 20.dp, top = 22.dp, bottom = 10.dp), fontSize = 22.sp, fontWeight = FontWeight.Bold)
}

@Composable
fun Notice(text: String, modifier: Modifier = Modifier) {
    Text(
        text, modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 24.dp),
        color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 15.sp,
    )
}
