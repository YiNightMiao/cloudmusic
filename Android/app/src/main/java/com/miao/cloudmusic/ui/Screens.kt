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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBackIos
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.miao.cloudmusic.data.Accounts
import com.miao.cloudmusic.data.Cookies
import com.miao.cloudmusic.data.ExternalMusic
import com.miao.cloudmusic.data.Library
import com.miao.cloudmusic.data.Source
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import com.miao.cloudmusic.data.MusicException
import com.miao.cloudmusic.data.NetEase
import com.miao.cloudmusic.data.Playlist
import com.miao.cloudmusic.data.Song
import com.miao.cloudmusic.playback.Player
import kotlinx.coroutines.delay

@Composable
fun HomeScreen(padding: PaddingValues, onAccount: () -> Unit, onOpen: (Playlist) -> Unit) {
    val api = Library.api
    LaunchedEffect(api) { if (Library.home.isEmpty()) Library.loadHome() }
    val picks = Library.home.take(6)
    val more = Library.home.drop(6).take(12)
    LazyColumn(Modifier.fillMaxSize(), contentPadding = padding, verticalArrangement = Arrangement.spacedBy(28.dp)) {
        item { PageHeader("主页", onAccount, Modifier.statusBarsPadding().padding(top = 6.dp)) }
        Library.homeError?.let { item { Notice(it) } }
        if (Library.homeLoading && Library.home.isEmpty()) item { Loading() }
        if (picks.isNotEmpty()) item {
            Shelf("为你精选") { items(picks, key = { it.id }) { PickCard(it) { onOpen(it) } } }
        }
        if (more.isNotEmpty()) item {
            Shelf("更多推荐") { items(more, key = { it.id }) { PlaylistCard(it, Modifier.width(160.dp)) { onOpen(it) } } }
        }
        if (Library.home.isEmpty() && !Library.homeLoading && Library.homeError == null) item {
            EmptyState(Icons.Rounded.MusicNote, "暂时没有推荐", "稍后再来，发现更多音乐。", Modifier.padding(top = 80.dp))
        }
    }
}

/** A titled row that scrolls sideways, like the shelves of Apple Music's home page. */
@Composable
private fun Shelf(title: String, content: androidx.compose.foundation.lazy.LazyListScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
            SectionTitle(title)
            Icon(Icons.Rounded.ChevronRight, null, Modifier.size(24.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), content = content)
    }
}

@Composable
fun DiscoverScreen(padding: PaddingValues, onAccount: () -> Unit, onOpen: (Playlist) -> Unit) {
    val api = Library.api
    LaunchedEffect(api) { if (Library.home.isEmpty()) Library.loadHome() }
    PlaylistGrid(padding) {
        wide { PageHeader("发现", onAccount, Modifier.statusBarsPadding().padding(top = 6.dp, bottom = 4.dp)) }
        Library.homeError?.let { wide { Notice(it) } }
        cards(Library.home, onOpen)
        if (Library.homeLoading) wide { Loading() }
    }
}

@Composable
private fun PlaylistGrid(padding: PaddingValues, content: LazyGridScope.() -> Unit) {
    LazyVerticalGrid(
        GridCells.Fixed(COLUMNS), Modifier.fillMaxSize(), contentPadding = padding,
        horizontalArrangement = Arrangement.spacedBy(20.dp), verticalArrangement = Arrangement.spacedBy(26.dp), content = content,
    )
}

private fun LazyGridScope.wide(content: @Composable () -> Unit) = item(span = { GridItemSpan(maxLineSpan) }) { content() }

private fun LazyGridScope.cards(playlists: List<Playlist>, onOpen: (Playlist) -> Unit) {
    items(playlists.size, key = { playlists[it].id }) { index ->
        // The grid has no side padding of its own so that headers can reach the screen edges.
        PlaylistCard(playlists[index], Modifier.padding(start = if (index % COLUMNS == 0) 20.dp else 0.dp, end = if (index % COLUMNS == COLUMNS - 1) 20.dp else 0.dp)) {
            onOpen(playlists[index])
        }
    }
}

private const val COLUMNS = 2

@Composable
fun LibraryScreen(padding: PaddingValues, onAccount: () -> Unit, onCategory: (Boolean) -> Unit, onOpen: (Playlist) -> Unit) {
    val api = Library.api
    LaunchedEffect(api) { Library.refresh() }
    if (Library.profile == null && !Library.loading) {
        Column(Modifier.fillMaxSize().padding(padding), verticalArrangement = Arrangement.Center) {
            EmptyState(
                Icons.Rounded.LibraryMusic, "你的音乐，都在这里",
                Library.error ?: "登录网易云账号，同步你创建和收藏的歌单。",
            ) { PillButton(if (Library.hasSession) "重新登录" else "连接网易云音乐") { if (Library.hasSession) Library.signOut(); onAccount() } }
        }
        return
    }
    PlaylistGrid(padding) {
        wide { PageHeader("资料库", onAccount, Modifier.statusBarsPadding().padding(top = 6.dp)) }
        Library.error?.let { wide { Notice(it) } }
        if (Library.playlists.isEmpty()) {
            wide { if (Library.loading) Loading() else EmptyState(Icons.AutoMirrored.Rounded.QueueMusic, "没有找到歌单", modifier = Modifier.padding(top = 60.dp)) }
        } else {
            wide {
                Column(Modifier.padding(horizontal = 20.dp)) {
                    CategoryRow("创建的歌单", Icons.AutoMirrored.Rounded.QueueMusic) { onCategory(false) }
                    CategoryRow("收藏的歌单", Icons.Rounded.StarBorder) { onCategory(true) }
                }
            }
            wide { SectionTitle("所有歌单", Modifier.padding(horizontal = 20.dp)) }
            cards(Library.playlists, onOpen)
        }
    }
}

@Composable
private fun CategoryRow(title: String, icon: ImageVector, onOpen: () -> Unit) {
    Column(Modifier.fillMaxWidth().pressable(onOpen, 0.98f)) {
        Row(Modifier.padding(vertical = 13.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, null, Modifier.width(32.dp).height(26.dp), tint = Accent)
            Spacer(Modifier.width(16.dp))
            Text(title, Modifier.weight(1f), fontSize = 20.sp)
            Icon(Icons.Rounded.ChevronRight, null, Modifier.size(22.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f))
        }
        Hairline(Modifier.padding(start = 48.dp))
    }
}

@Composable
fun CategoryScreen(saved: Boolean, padding: PaddingValues, onBack: () -> Unit, onOpen: (Playlist) -> Unit) {
    PlaylistGrid(padding) {
        wide {
            Column(Modifier.statusBarsPadding()) {
                BackButton(onBack, Modifier.padding(start = 12.dp, top = 6.dp))
                Text(
                    if (saved) "收藏的歌单" else "创建的歌单", Modifier.padding(start = 20.dp, top = 6.dp),
                    fontSize = 34.sp, fontWeight = FontWeight.Bold,
                )
            }
        }
        cards(if (saved) Library.collected else Library.created, onOpen)
    }
}

@Composable
fun BackButton(onBack: () -> Unit, modifier: Modifier = Modifier) {
    Box(
        modifier.size(44.dp).pressable(onBack, 0.86f, "返回").padding(4.dp).clip(CircleShape)
            .background(MaterialTheme.colorScheme.onBackground.copy(alpha = 0.1f)),
        contentAlignment = Alignment.Center,
    ) { Icon(Icons.AutoMirrored.Rounded.ArrowBackIos, null, Modifier.padding(start = 6.dp).size(17.dp)) }
}

@Composable
fun SearchScreen(padding: PaddingValues, onAccount: () -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    var submitted by rememberSaveable { mutableStateOf("") }
    // One search box asks every service at once.
    val results = remember { mutableStateMapOf<Source, List<Song>>() }
    val errors = remember { mutableStateMapOf<Source, String>() }
    var loading by remember { mutableStateOf(false) }
    val keyboard = LocalSoftwareKeyboardController.current
    val api = Library.api
    val sessions = Source.entries.map { Accounts.cookie(it) }
    LaunchedEffect(submitted, api, sessions) {
        results.clear()
        errors.clear()
        if (submitted.isBlank()) return@LaunchedEffect
        loading = true
        coroutineScope {
            for (source in Source.entries) launch {
                try {
                    results[source] = if (source == Source.NetEase) api.search(submitted)
                    else ExternalMusic.songs(submitted, source, Accounts.cookie(source))
                } catch (failure: MusicException) {
                    errors[source] = failure.message ?: "搜索失败"
                }
            }
        }
        loading = false
    }
    // One list for all services: each one's results keep their own order and take turns, and a
    // recording several services have is listed once, from the first that offered it. Versions
    // within one service all stay.
    val songs = remember(results.toMap()) {
        val longest = results.values.maxOfOrNull { it.size } ?: 0
        val merged = mutableListOf<Song>()
        for (rank in 0 until longest) for (source in Source.entries) {
            val song = results[source]?.getOrNull(rank) ?: continue
            val listed = merged.any { it.source != song.source && it.isRecording(song.name, song.artists.firstOrNull().orEmpty(), song.duration) }
            if (!listed) merged += song
        }
        merged
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
        item { PageHeader("搜索", onAccount, Modifier.statusBarsPadding().padding(top = 6.dp)) }
        item {
            Row(
                Modifier.padding(horizontal = 20.dp, vertical = 12.dp).fillMaxWidth().height(40.dp)
                    .clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.surfaceVariant)
                    .padding(horizontal = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Rounded.Search, null, Modifier.size(20.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.width(6.dp))
                Box(Modifier.weight(1f)) {
                    if (query.isEmpty()) Text("歌曲、歌手、专辑", color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 17.sp)
                    BasicTextField(
                        query, { query = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                        textStyle = TextStyle(color = MaterialTheme.colorScheme.onBackground, fontSize = 17.sp),
                        cursorBrush = SolidColor(Accent),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                        keyboardActions = KeyboardActions(onSearch = { submitted = query.trim(); keyboard?.hide() }),
                    )
                }
            }
        }
        if (loading) item { Loading() }
        if (!loading && errors.isEmpty() && submitted.isNotBlank() && songs.isEmpty()) item {
            EmptyState(Icons.Rounded.Search, "没有结果", "没有找到“$submitted”。", Modifier.padding(top = 60.dp))
        }
        // A service that failed is named only when nothing else answered for it to hide behind.
        if (!loading && songs.isEmpty()) errors.values.firstOrNull()?.let { item { Notice(it) } }
        items(songs, key = { it.id }) { SongRow(it, songs, showSource = true) }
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
            Column(Modifier.fillMaxWidth().statusBarsPadding()) {
                BackButton(onBack, Modifier.padding(start = 12.dp, top = 6.dp))
                Artwork(
                    playlist.artwork,
                    Modifier.align(Alignment.CenterHorizontally).padding(top = 4.dp).size(240.dp)
                        .shadow(18.dp, RoundedCornerShape(12.dp), ambientColor = Color.Black, spotColor = Color.Black),
                    corner = 12.dp, pixels = 700,
                )
                Column(Modifier.padding(horizontal = 20.dp, vertical = 22.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(playlist.name, fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold)
                    Text("网易云音乐", color = Accent, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                    playlist.description?.takeIf { it.isNotBlank() }?.let {
                        Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 15.sp, lineHeight = 20.sp, maxLines = 4, overflow = TextOverflow.Ellipsis)
                    }
                    val list = songs.orEmpty()
                    PillButton("播放", Modifier.padding(top = 8.dp).fillMaxWidth(), Icons.Rounded.PlayArrow, enabled = list.isNotEmpty()) {
                        Player.play(list.first(), list)
                    }
                }
            }
        }
        if (songs == null && error == null) item { Loading() }
        error?.let { item { Notice(it) } }
        if (songs?.isEmpty() == true) item { EmptyState(Icons.AutoMirrored.Rounded.QueueMusic, "歌单中还没有歌曲") }
        items(songs.orEmpty(), key = { it.id }) { SongRow(it, songs.orEmpty()) }
    }
}

/** Account and connection settings, shown as a sheet over the tabs. */
@Composable
fun SettingsSheet(onClose: () -> Unit) {
    Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surfaceVariant).statusBarsPadding().navigationBarsPadding().verticalScroll(rememberScrollState())) {
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 12.dp, top = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("账号", Modifier.weight(1f), fontSize = 28.sp, fontWeight = FontWeight.Bold)
            Box(
                Modifier.size(44.dp).pressable(onClose, 0.86f, "关闭").padding(6.dp).clip(CircleShape)
                    .background(MaterialTheme.colorScheme.onBackground.copy(alpha = 0.1f)),
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.Rounded.Close, null, Modifier.size(18.dp)) }
        }
        val profile = Library.profile
        val api = Library.api
        LaunchedEffect(api) { Library.refresh() }
        if (Library.hasSession) {
            Row(
                Modifier.padding(20.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(MaterialTheme.colorScheme.background).padding(16.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Avatar(profile?.avatar, 48.dp)
                Spacer(Modifier.width(14.dp))
                Column(Modifier.weight(1f)) {
                    Text(profile?.nickname ?: "网易云音乐", fontSize = 17.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(if (profile == null) Library.error ?: "正在同步…" else "已登录网易云音乐", fontSize = 14.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            Text(
                "退出登录",
                Modifier.padding(horizontal = 20.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(MaterialTheme.colorScheme.background)
                    .pressable({ Library.signOut() }, 0.98f).padding(16.dp),
                color = Accent, fontSize = 17.sp,
            )
        } else {
            Login()
        }
        var signingIn by remember { mutableStateOf<Source?>(null) }
        Text("其他平台账号", Modifier.padding(start = 36.dp, top = 22.dp, bottom = 8.dp), fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Column(Modifier.padding(horizontal = 20.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(MaterialTheme.colorScheme.background)) {
            for (source in listOf(Source.Kugou, Source.QQ)) {
                val signedIn = Accounts.isSignedIn(source)
                Row(Modifier.padding(start = 16.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f).padding(vertical = 11.dp)) {
                        Text(source.title, fontSize = 17.sp)
                        Text(if (signedIn) "已登录" else "未登录", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    // A session can expire while still looking signed in, so signing in again stays possible.
                    Text(if (signedIn) "重新登录" else "登录", Modifier.pressable({ signingIn = source }, 0.9f).padding(10.dp), color = Accent, fontSize = 16.sp)
                    if (signedIn) Text("退出", Modifier.pressable({ Accounts.signOut(source) }, 0.9f).padding(10.dp), color = Accent, fontSize = 16.sp)
                }
                if (source == Source.Kugou) Hairline(Modifier.padding(start = 16.dp))
            }
        }
        Text(
            "登录后可以搜索并播放这些平台的更多歌曲。登录状态只保存在本机。",
            Modifier.padding(start = 36.dp, end = 36.dp, top = 8.dp, bottom = 20.dp), fontSize = 13.sp, lineHeight = 18.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        signingIn?.let { source -> ExternalLogin(source) { signingIn = null } }
    }
}

/** Shows the service's own sign-in page and closes once its session cookies appear. */
@Composable
private fun ExternalLogin(source: Source, onClose: () -> Unit) {
    val home = if (source == Source.QQ) "https://y.qq.com/n/ryqq/profile" else "https://www.kugou.com/"
    val cookies = remember { CookieManager.getInstance() }
    var ready by remember { mutableStateOf(false) }
    LaunchedEffect(source) {
        // A clean slate each time, so signing out really signs out and another account can sign in.
        cookies.removeAllCookies { ready = true }
        while (true) {
            delay(1000)
            val header = cookies.getCookie(home).orEmpty()
            if (ready && Cookies(header).isSignedIn(source)) {
                Accounts.signIn(source, header)
                onClose()
                return@LaunchedEffect
            }
        }
    }
    Dialog(onClose, DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).statusBarsPadding().navigationBarsPadding()) {
            Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("登录${source.title}", Modifier.weight(1f), fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                Text("取消", Modifier.pressable(onClose, 0.9f).padding(12.dp), color = Accent, fontSize = 17.sp)
            }
            if (ready) AndroidView(
                factory = { context ->
                    WebView(context).apply {
                        settings.javaScriptEnabled = true
                        settings.domStorageEnabled = true
                        // Both sites only offer their full sign-in dialog to desktop browsers.
                        settings.userAgentString = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
                        settings.useWideViewPort = true
                        // Zooming out to fit all of 酷狗's page would shrink its 1000 points of content
                        // to a narrow column, so the zoom is set to fit that content instead.
                        if (source == Source.Kugou) setInitialScale(context.resources.displayMetrics.widthPixels * 100 / 1000)
                        else settings.loadWithOverviewMode = true
                        settings.builtInZoomControls = true
                        settings.displayZoomControls = false
                        cookies.setAcceptThirdPartyCookies(this, true)
                        webViewClient = object : WebViewClient() {
                            // 酷狗 puts 1000 points of content in a much wider page and centers its
                            // 440-point sign-in dialog in that page. The page is told to be as wide as
                            // its content, and the dialog is opened and stretched across the screen.
                            override fun onPageFinished(view: WebView, url: String?) {
                                if (source != Source.Kugou) return
                                view.evaluateJavascript(
                                    """
                                    (function () {
                                      if (document.getElementById('cloudmusic')) return;
                                      var meta = document.createElement('meta');
                                      meta.name = 'viewport';
                                      meta.content = 'width=1000';
                                      document.head.appendChild(meta);
                                      var style = document.createElement('style');
                                      style.id = 'cloudmusic';
                                      style.textContent = 'html, body { overflow-x: hidden !important }' +
                                        '#KgPopupLoginBox { position: fixed !important; left: 0 !important; top: 160px !important;' +
                                        ' margin: 0 !important; transform-origin: 0 0; transform: scale(2.27) }';
                                      document.head.appendChild(style);
                                      var open = document.querySelector('.cmhead1_d5._login');
                                      if (open) open.click();
                                    })()
                                    """.trimIndent(),
                                    null,
                                )
                            }
                        }
                        loadUrl(home)
                    }
                },
                onRelease = { it.destroy() },
                modifier = Modifier.weight(1f).fillMaxWidth(),
            ) else Loading(Modifier.weight(1f))
            Text(
                "在页面上点「登录」并完成登录，云间会自动保存登录状态并关闭此页。",
                Modifier.fillMaxWidth().padding(12.dp), fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center,
            )
        }
    }
}

@Composable
private fun Login(modifier: Modifier = Modifier) {
    var code by remember { mutableStateOf<Bitmap?>(null) }
    var status by remember { mutableStateOf("正在获取二维码…") }
    var attempt by remember { mutableIntStateOf(0) }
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
                    803 -> { Library.adopt(client); Library.refresh(); return@LaunchedEffect }
                }
            }
        } catch (failure: MusicException) {
            status = failure.message ?: "登录失败"
        }
    }
    Column(modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text("连接网易云音乐", fontSize = 24.sp, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(24.dp))
        Box(Modifier.size(232.dp).clip(RoundedCornerShape(24.dp)).background(Color.White), contentAlignment = Alignment.Center) {
            val image = code
            if (image == null) CircularProgressIndicator(color = Accent)
            else Image(image.asImageBitmap(), "登录二维码", Modifier.size(200.dp))
        }
        Spacer(Modifier.height(20.dp))
        Text(status, color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 15.sp, textAlign = TextAlign.Center)
    }
}

private fun qrCode(text: String, size: Int = 600): Bitmap {
    val matrix = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, size, size, mapOf(EncodeHintType.MARGIN to 0))
    val pixels = IntArray(size * size) { if (matrix[it % size, it / size]) 0xFF000000.toInt() else 0xFFFFFFFF.toInt() }
    return Bitmap.createBitmap(pixels, size, size, Bitmap.Config.ARGB_8888)
}
