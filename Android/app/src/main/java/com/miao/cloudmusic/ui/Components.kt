package com.miao.cloudmusic.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.miao.cloudmusic.data.Library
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

/** Shrinks and dims slightly while pressed, then springs back, the way buttons respond on iOS. */
@Composable
fun Modifier.pressable(onClick: () -> Unit, pressedScale: Float = 0.96f, label: String? = null): Modifier {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) pressedScale else 1f, if (pressed) smooth(900f) else jelly(380f), label = "press")
    return graphicsLayer { scaleX = scale; scaleY = scale; alpha = if (pressed) 0.72f else 1f }
        .clickable(interactionSource = source, indication = null, onClickLabel = label, onClick = onClick)
}

fun clock(seconds: Float): String {
    val total = seconds.toInt().coerceAtLeast(0)
    return "%d:%02d".format(total / 60, total % 60)
}

@Composable
fun SongRow(song: Song, queue: List<Song>, modifier: Modifier = Modifier, showSource: Boolean = false) {
    val current = Player.song?.id == song.id
    Column(modifier.fillMaxWidth().pressable({ Player.play(song, queue) }, 0.98f)) {
        Row(Modifier.padding(start = 20.dp, end = 8.dp, top = 7.dp, bottom = 7.dp), verticalAlignment = Alignment.CenterVertically) {
            Artwork(song.artwork, Modifier.size(48.dp), corner = 6.dp, pixels = 160)
            Spacer(Modifier.width(13.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    song.name, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    color = if (current) Accent else MaterialTheme.colorScheme.onBackground,
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (showSource) Text(
                        song.source.title.removeSuffix("音乐").trim(),
                        Modifier.padding(end = 6.dp).clip(RoundedCornerShape(4.dp))
                            .background(MaterialTheme.colorScheme.onBackground.copy(alpha = 0.1f)).padding(horizontal = 5.dp, vertical = 1.dp),
                        fontSize = 10.sp, lineHeight = 13.sp, fontWeight = FontWeight.Medium, maxLines = 1,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Text(
                        song.artistName, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            if (song.duration > 0) {
                Text(clock(song.duration.toFloat()), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f))
            }
            Box(Modifier.size(44.dp), contentAlignment = Alignment.Center) {
                Icon(
                    if (current) Icons.Rounded.GraphicEq else Icons.Rounded.PlayArrow, null, Modifier.size(20.dp),
                    tint = if (current) Accent else MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Hairline(Modifier.padding(start = 81.dp))
    }
}

@Composable
fun Hairline(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(0.5.dp).background(MaterialTheme.colorScheme.onBackground.copy(alpha = 0.12f)))
}

@Composable
fun PlaylistCard(playlist: Playlist, modifier: Modifier = Modifier, onOpen: () -> Unit) {
    Column(modifier.pressable(onOpen)) {
        Artwork(playlist.artwork, Modifier.fillMaxWidth(), corner = 9.dp, pixels = 400)
        Spacer(Modifier.height(10.dp))
        Text(playlist.name, fontSize = 15.sp, lineHeight = 20.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
        playlist.trackCount?.let {
            Text("$it 首歌曲", Modifier.padding(top = 3.dp), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** The tall editorial card of the first home shelf: artwork to the edges with its title over a scrim. */
@Composable
fun PickCard(playlist: Playlist, onOpen: () -> Unit) {
    val shape = RoundedCornerShape(16.dp)
    Box(
        Modifier.size(252.dp, 336.dp).pressable(onOpen).clip(shape).background(MaterialTheme.colorScheme.surfaceVariant)
            .border(0.5.dp, Color.White.copy(alpha = 0.08f), shape),
    ) {
        AsyncImage(
            secureArtwork(playlist.artwork, 700), null, contentScale = ContentScale.Crop,
            modifier = Modifier.align(Alignment.Center).requiredSize(336.dp),
        )
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 0.75f to Color.Black.copy(alpha = 0.25f), 1f to Color.Black.copy(alpha = 0.82f))))
        Column(Modifier.align(Alignment.BottomStart).padding(14.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(playlist.name, color = Color.White, fontSize = 15.sp, lineHeight = 20.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(
                playlist.description ?: "网易云音乐", color = Color.White.copy(alpha = 0.78f), fontSize = 12.sp,
                lineHeight = 16.sp, maxLines = 2, overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/** The large page title with the account button beside it. */
@Composable
fun PageHeader(title: String, onAccount: () -> Unit, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth().padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f), fontSize = 34.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.35.sp)
        Box(Modifier.size(44.dp).pressable(onAccount, 0.9f, "账号与连接设置"), contentAlignment = Alignment.Center) {
            Avatar(Library.profile?.avatar, 36.dp)
        }
    }
}

@Composable
fun Avatar(url: String?, size: Dp) {
    Box(Modifier.size(size).clip(CircleShape).background(Accent.copy(alpha = 0.16f)), contentAlignment = Alignment.Center) {
        Icon(Icons.Rounded.Person, null, Modifier.size(size * 0.62f), tint = Accent)
        if (url != null) AsyncImage(secureArtwork(url, 120), null, contentScale = ContentScale.Crop, modifier = Modifier.matchParentSize())
    }
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(text, modifier, fontSize = 22.sp, fontWeight = FontWeight.Bold)
}

@Composable
fun Notice(text: String, modifier: Modifier = Modifier) {
    Text(
        text, modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 24.dp),
        color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 15.sp,
    )
}

/** What a page shows when it has nothing to list: a symbol, a headline and what to do next. */
@Composable
fun EmptyState(icon: ImageVector, title: String, detail: String? = null, modifier: Modifier = Modifier, action: (@Composable () -> Unit)? = null) {
    Column(modifier.fillMaxWidth().padding(horizontal = 40.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Icon(icon, null, Modifier.size(52.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(14.dp))
        Text(title, fontSize = 22.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
        detail?.let {
            Text(it, Modifier.padding(top = 6.dp), fontSize = 15.sp, lineHeight = 20.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        }
        action?.let {
            Spacer(Modifier.height(18.dp))
            it()
        }
    }
}

@Composable
fun PillButton(text: String, modifier: Modifier = Modifier, icon: ImageVector? = null, enabled: Boolean = true, onClick: () -> Unit) {
    Row(
        modifier.clip(RoundedCornerShape(12.dp)).background(if (enabled) Accent else Accent.copy(alpha = 0.4f))
            .pressable({ if (enabled) onClick() }).padding(horizontal = 22.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.Center,
    ) {
        icon?.let {
            Icon(it, null, Modifier.size(22.dp), tint = Color.White)
            Spacer(Modifier.width(4.dp))
        }
        Text(text, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun Loading(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) {
        CircularProgressIndicator(Modifier.size(26.dp), color = MaterialTheme.colorScheme.onSurfaceVariant, strokeWidth = 2.5.dp)
    }
}
