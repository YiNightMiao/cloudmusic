package com.miao.cloudmusic.ui

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBackIos
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.miao.cloudmusic.data.Library
import com.miao.cloudmusic.data.MusicException
import com.miao.cloudmusic.data.NetEase
import com.miao.cloudmusic.data.Playlist
import com.miao.cloudmusic.data.Song
import com.miao.cloudmusic.playback.Player
import kotlinx.coroutines.delay

@Composable
fun HomeScreen(padding: PaddingValues, onOpen: (Playlist) -> Unit) {
    var playlists by remember { mutableStateOf<List<Playlist>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    val api = Library.api
    LaunchedEffect(api) {
        error = null
        try { playlists = api.recommendedPlaylists(30) } catch (failure: MusicException) { error = failure.message }
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
        item { LargeTitle("主页", Modifier.statusBarsPadding().padding(top = 28.dp)) }
        error?.let { item { Notice(it) } }
        if (playlists.isEmpty() && error == null) item { Loading() }
        // Rows of ten, each scrolling sideways like the shelves in Apple Music.
        val titles = listOf("推荐歌单", "为你精选", "更多歌单")
        playlists.chunked(10).forEachIndexed { index, shelf ->
            item { SectionTitle(titles.getOrElse(index) { "更多歌单" }) }
            item {
                LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    items(shelf, key = { it.id }) { PlaylistCard(it, if (index == 0) 190.dp else 150.dp) { onOpen(it) } }
                }
            }
        }
    }
}

@Composable
fun LibraryScreen(padding: PaddingValues, onOpen: (Playlist) -> Unit) {
    var signingIn by rememberSaveable { mutableStateOf(false) }
    val api = Library.api
    LaunchedEffect(api) { Library.refresh() }
    if (signingIn && !Library.hasSession) {
        LoginScreen(padding) { signingIn = false }
        return
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
        item { LargeTitle("资料库", Modifier.statusBarsPadding().padding(top = 28.dp)) }
        if (!Library.hasSession) {
            item {
                Notice("登录网易云音乐后，这里会显示你创建和收藏的歌单。")
                PillButton("扫码登录", Modifier.padding(horizontal = 20.dp)) { signingIn = true }
            }
            return@LazyColumn
        }
        Library.profile?.let { profile ->
            item {
                Row(Modifier.padding(horizontal = 20.dp, vertical = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Artwork(profile.avatar, Modifier.size(44.dp), corner = 22.dp, pixels = 120)
                    Spacer(Modifier.width(12.dp))
                    Text(profile.nickname, Modifier.weight(1f), fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                    Text("退出登录", Modifier.pressable({ Library.signOut() }), color = Accent, fontSize = 15.sp)
                }
            }
        }
        Library.error?.let { item { Notice(it) } }
        if (Library.profile == null && !Library.loading && Library.error != null) {
            item {
                PillButton("重新登录", Modifier.padding(horizontal = 20.dp)) {
                    Library.signOut()
                    signingIn = true
                }
            }
        }
        if (Library.loading && Library.playlists.isEmpty()) item { Loading() }
        if (Library.created.isNotEmpty()) item { SectionTitle("创建的歌单") }
        items(Library.created, key = { it.id }) { PlaylistRow(it) { onOpen(it) } }
        if (Library.collected.isNotEmpty()) item { SectionTitle("收藏的歌单") }
        items(Library.collected, key = { it.id }) { PlaylistRow(it) { onOpen(it) } }
    }
}

@Composable
fun LoginScreen(padding: PaddingValues, onCancel: () -> Unit) {
    var code by remember { mutableStateOf<Bitmap?>(null) }
    var status by remember { mutableStateOf("正在获取二维码…") }
    var attempt by remember { mutableStateOf(0) }
    LaunchedEffect(attempt) {
        val client = NetEase()
        try {
            val key = client.qrKey()
            code = qrCode(client.qrLink(key))
            status = "用网易云音乐 App 扫码登录"
            while (true) {
                delay(2000)
                when (client.qrStatus(key)) {
                    800 -> { status = "二维码已过期，正在刷新…"; attempt++; return@LaunchedEffect }
                    802 -> status = "已扫码，请在手机上确认"
                    803 -> { Library.adopt(client); return@LaunchedEffect }
                }
            }
        } catch (failure: MusicException) {
            status = failure.message ?: "登录失败"
        }
    }
    Column(
        Modifier.fillMaxSize().padding(padding).statusBarsPadding().padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
    ) {
        Text("登录网易云音乐", fontSize = 28.sp, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(28.dp))
        Box(
            Modifier.size(232.dp).clip(RoundedCornerShape(24.dp)).background(Color.White),
            contentAlignment = Alignment.Center,
        ) {
            val image = code
            if (image == null) CircularProgressIndicator(color = Accent)
            else Image(image.asImageBitmap(), "登录二维码", Modifier.size(200.dp))
        }
        Spacer(Modifier.height(20.dp))
        Text(status, color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 15.sp, textAlign = TextAlign.Center)
        Spacer(Modifier.height(28.dp))
        Text("取消", Modifier.pressable(onCancel).padding(12.dp), color = Accent, fontSize = 17.sp)
    }
}

private fun qrCode(text: String, size: Int = 600): Bitmap {
    val matrix = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, size, size, mapOf(EncodeHintType.MARGIN to 0))
    val pixels = IntArray(size * size) { if (matrix[it % size, it / size]) 0xFF000000.toInt() else 0xFFFFFFFF.toInt() }
    return Bitmap.createBitmap(pixels, size, size, Bitmap.Config.ARGB_8888)
}

@Composable
fun SearchScreen(padding: PaddingValues) {
    var query by rememberSaveable { mutableStateOf("") }
    var submitted by rememberSaveable { mutableStateOf("") }
    var songs by remember { mutableStateOf<List<Song>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val keyboard = LocalSoftwareKeyboardController.current
    val api = Library.api
    LaunchedEffect(submitted, api) {
        songs = emptyList()
        error = null
        if (submitted.isBlank()) return@LaunchedEffect
        loading = true
        try { songs = api.search(submitted) } catch (failure: MusicException) { error = failure.message }
        loading = false
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
        item { LargeTitle("搜索", Modifier.statusBarsPadding().padding(top = 28.dp)) }
        item {
            Row(
                Modifier.padding(horizontal = 20.dp, vertical = 12.dp).fillMaxWidth().height(40.dp)
                    .clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.surfaceVariant)
                    .padding(horizontal = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Rounded.Search, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.width(6.dp))
                Box(Modifier.weight(1f)) {
                    if (query.isEmpty()) Text("歌曲、歌手、专辑", color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 16.sp)
                    BasicTextField(
                        query, { query = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                        textStyle = TextStyle(color = MaterialTheme.colorScheme.onBackground, fontSize = 16.sp),
                        cursorBrush = SolidColor(Accent),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                        keyboardActions = KeyboardActions(onSearch = { submitted = query.trim(); keyboard?.hide() }),
                    )
                }
            }
        }
        if (loading) item { Loading() }
        error?.let { item { Notice(it) } }
        if (!loading && error == null && submitted.isNotBlank() && songs.isEmpty()) item { Notice("没有找到“$submitted”。") }
        items(songs, key = { it.id }) { SongRow(it, songs) }
    }
}

@Composable
fun PlaylistScreen(playlist: Playlist, padding: PaddingValues, onBack: () -> Unit) {
    var songs by remember { mutableStateOf<List<Song>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    val api = Library.api
    LaunchedEffect(playlist.id, api) {
        try { songs = api.playlistSongs(playlist.id) } catch (failure: MusicException) { error = failure.message }
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
        item {
            Column(Modifier.fillMaxWidth().statusBarsPadding(), horizontalAlignment = Alignment.CenterHorizontally) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp)) {
                    Box(
                        Modifier.size(40.dp).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant)
                            .pressable(onBack),
                        contentAlignment = Alignment.Center,
                    ) { Icon(Icons.AutoMirrored.Rounded.ArrowBackIos, "返回", Modifier.padding(start = 6.dp).size(18.dp), tint = Accent) }
                }
                Artwork(playlist.artwork, Modifier.fillMaxWidth(0.62f), corner = 12.dp, pixels = 600)
                Spacer(Modifier.height(16.dp))
                Text(
                    playlist.name, Modifier.padding(horizontal = 28.dp), fontSize = 21.sp,
                    fontWeight = FontWeight.Bold, textAlign = TextAlign.Center,
                )
                Spacer(Modifier.height(14.dp))
                val list = songs.orEmpty()
                PillButton("播放", icon = true, enabled = list.isNotEmpty()) { Player.play(list.first(), list) }
                Spacer(Modifier.height(14.dp))
            }
        }
        if (songs == null && error == null) item { Loading() }
        error?.let { item { Notice(it) } }
        items(songs.orEmpty(), key = { it.id }) { SongRow(it, songs.orEmpty()) }
    }
}

@Composable
fun PillButton(text: String, modifier: Modifier = Modifier, icon: Boolean = false, enabled: Boolean = true, onClick: () -> Unit) {
    Row(
        modifier.clip(RoundedCornerShape(14.dp)).background(if (enabled) Accent else Accent.copy(alpha = 0.4f))
            .pressable({ if (enabled) onClick() }).padding(horizontal = 44.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon) Icon(Icons.Rounded.PlayArrow, null, tint = Color.White)
        Text(text, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun Loading() {
    Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) {
        CircularProgressIndicator(Modifier.size(26.dp), color = MaterialTheme.colorScheme.onSurfaceVariant, strokeWidth = 2.5.dp)
    }
}
