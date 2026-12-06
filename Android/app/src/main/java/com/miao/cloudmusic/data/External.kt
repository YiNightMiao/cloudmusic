package com.miao.cloudmusic.data

import android.content.Context
import androidx.compose.runtime.mutableStateMapOf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.net.URLDecoder
import java.security.MessageDigest
import java.util.Base64
import java.util.concurrent.TimeUnit

/**
 * Search, streams and lyrics on services other than NetEase, using the requests their websites make.
 * `cookie` is the signed-in web session, or empty for an anonymous request.
 */
object ExternalMusic {
    private val client = OkHttpClient.Builder().callTimeout(12, TimeUnit.SECONDS).build()

    suspend fun songs(keywords: String, source: Source, cookie: String): List<Song> = when (source) {
        Source.NetEase -> emptyList()
        Source.Kugou -> kugouSongs(keywords)
        Source.QQ -> qqSongs(keywords, cookie)
    }

    /** Throws when the service withholds the stream, which it does for most songs without a login. */
    suspend fun streamUrl(source: Source, key: String, cookie: String): String = when (source) {
        Source.NetEase -> throw unavailable(source)
        Source.Kugou -> kugouTrack(key, cookie).string("play_url")?.takeIf { it.startsWith("http") } ?: throw unavailable(source)
        Source.QQ -> {
            val reply = qq(cookie) {
                put("module", "vkey.GetVkeyServer")
                put("method", "CgiGetVkey")
                putJsonObject("param") {
                    put("guid", "10000")
                    putJsonArray("songmid") { add(key) }
                    putJsonArray("songtype") { add(0) }
                    put("uin", Cookies(cookie).qqAccount)
                    put("loginflag", 1)
                    put("platform", "20")
                }
            }
            val path = reply.array("midurlinfo").firstOrNull().string("purl")?.takeIf { it.isNotEmpty() } ?: throw unavailable(source)
            "https://aqqmusic.tc.qq.com/$path"
        }
    }

    suspend fun lyrics(song: Song, cookie: String): List<LyricLine> {
        val key = song.key ?: return emptyList()
        return when (song.source) {
            Source.NetEase -> emptyList()
            Source.Kugou -> LyricParser.compose(kugouTrack(key, cookie).string("lyrics").orEmpty(), null, null, song.artists)
            Source.QQ -> {
                val reply = qq(cookie) {
                    put("module", "music.musichallSong.PlayLyricInfo")
                    put("method", "GetPlayLyricInfo")
                    putJsonObject("param") {
                        put("songMID", key); put("crypt", 0); put("qrc", 0); put("trans", 1); put("roma", 0)
                    }
                }
                fun text(name: String) = reply.string(name)?.let { runCatching { String(Base64.getDecoder().decode(it)) }.getOrNull() }
                LyricParser.compose(text("lyric").orEmpty(), text("trans")?.takeIf { it.isNotBlank() }, null, song.artists)
            }
        }
    }

    /** The same recording on NetEase, if it has one. */
    suspend fun onNetEase(api: NetEase, name: String, artist: String, duration: Double): Song? {
        val found = try { api.search("$name $artist".trim(), limit = 10) } catch (_: MusicException) { return null }
        return found.firstOrNull { it.isRecording(name, artist, duration) }
    }

    /** A stream of the same recording from 酷狗 or QQ 音乐, for a song NetEase will not play. */
    suspend fun streamElsewhere(name: String, artist: String, duration: Double, cookie: (Source) -> String): String? {
        for (source in listOf(Source.Kugou, Source.QQ)) {
            val matches = try {
                songs("$name $artist".trim(), source, cookie(source)).filter { it.isRecording(name, artist, duration) }
            } catch (_: MusicException) { emptyList() }
            // A service often lists one recording several times, and may withhold only some of them.
            for (match in matches.take(3)) {
                try { return streamUrl(source, match.key ?: continue, cookie(source)) } catch (_: MusicException) { }
            }
        }
        return null
    }

    private fun unavailable(source: Source) = MusicException("${source.title}没有提供这首歌的播放地址。")

    // 酷狗

    private suspend fun kugou(address: String, extra: Map<String, String>, cookie: String = ""): JsonObject {
        val session = Cookies(cookie)
        val now = System.currentTimeMillis().toString()
        val device = session["kg_mid"] ?: now
        val parameters = sortedMapOf(
            "appid" to "1014", "clienttime" to now, "clientver" to "20000", "dfid" to (session["kg_dfid"] ?: "-"),
            "mid" to device, "platid" to "4", "srcappid" to "2919", "token" to session.kugouToken.orEmpty(),
            "userid" to (session.kugouAccount ?: "0"), "uuid" to device,
        ).apply { putAll(extra) }
        val secret = "NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt"
        val plain = secret + parameters.entries.joinToString("") { "${it.key}=${it.value}" } + secret
        val signature = MessageDigest.getInstance("MD5").digest(plain.toByteArray()).joinToString("") { "%02x".format(it) }
        val url = address.toHttpUrl().newBuilder().apply {
            parameters.forEach { (name, value) -> addQueryParameter(name, value) }
            addQueryParameter("signature", signature)
        }.build()
        return fetch(Request.Builder().url(url).header("Referer", "https://www.kugou.com/"), cookie)
    }

    private suspend fun kugouSongs(keywords: String): List<Song> {
        val reply = kugou(
            "https://complexsearch.kugou.com/v2/search/song",
            mapOf(
                "bitrate" to "0", "filter" to "10", "inputtype" to "0", "iscorrection" to "1", "isfuzzy" to "0",
                "keyword" to keywords, "page" to "1", "pagesize" to "20", "platform" to "WebFilter", "privilege_filter" to "0",
            ),
        )
        return reply.obj("data").array("lists").mapNotNull { item ->
            val key = item.string("EMixSongID")?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            Song.external(
                Source.Kugou, key, item.string("SongName") ?: return@mapNotNull null,
                item.string("SingerName").orEmpty().split("、").filter { it.isNotBlank() },
                item.string("AlbumName"), item.string("Image")?.replace("{size}", "240")?.let(::secureArtwork),
                item.double("Duration") ?: 0.0,
            )
        }
    }

    /** On failure 酷狗 sends an empty array where the track object would be. */
    private suspend fun kugouTrack(key: String, cookie: String): JsonObject =
        kugou("https://wwwapi.kugou.com/play/songinfo", mapOf("encode_album_audio_id" to key), cookie).obj("data")
            ?: throw unavailable(Source.Kugou)

    // QQ 音乐

    /** The search only answers the desktop client; streams and lyrics answer the web player. */
    private suspend fun qq(cookie: String, desktop: Boolean = false, call: kotlinx.serialization.json.JsonObjectBuilder.() -> Unit): JsonObject? {
        val session = Cookies(cookie)
        val body = buildJsonObject {
            putJsonObject("comm") {
                put("uin", session.qqAccount)
                put("format", "json")
                put("ct", if (desktop) 19 else 24)
                put("cv", if (desktop) 1859 else 0)
                session.qqTicket?.let { put("authst", it) }
            }
            putJsonObject("req", call)
        }
        val request = Request.Builder().url("https://u.y.qq.com/cgi-bin/musicu.fcg")
            .post(body.toString().toRequestBody("application/json".toMediaType())).header("Referer", "https://y.qq.com/")
        return fetch(request, cookie).obj("req").obj("data")
    }

    private suspend fun qqSongs(keywords: String, cookie: String): List<Song> {
        val full = try {
            qq(cookie, desktop = true) {
                put("module", "music.search.SearchCgiService")
                put("method", "DoSearchForQQMusicDesktop")
                putJsonObject("param") {
                    put("grp", 1); put("num_per_page", 20); put("page_num", 1); put("query", keywords); put("search_type", 0)
                }
            }
        } catch (_: MusicException) { null }
        val songs = full.obj("body").obj("song").array("list").mapNotNull { item ->
            val key = item.string("mid")?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            val album = item.obj("album")
            Song.external(
                Source.QQ, key, item.string("name") ?: return@mapNotNull null,
                item.array("singer").mapNotNull { it.string("name") }, album.string("name"),
                album.string("mid")?.takeIf { it.isNotEmpty() }?.let { "https://y.gtimg.cn/music/photo_new/T002R300x300M000$it.jpg" },
                item.double("interval") ?: 0.0,
            )
        }
        if (songs.isNotEmpty()) return songs
        // The full search often answers 2001 (sign in first) to anonymous callers; suggestions always answer.
        val url = "https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg".toHttpUrl().newBuilder()
            .addQueryParameter("key", keywords).addQueryParameter("format", "json").build()
        val reply = fetch(Request.Builder().url(url).header("Referer", "https://y.qq.com/"), "")
        return reply.obj("data").obj("song").array("itemlist").mapNotNull { item ->
            val key = item.string("mid")?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            Song.external(
                Source.QQ, key, item.string("name") ?: return@mapNotNull null,
                item.string("singer").orEmpty().split("/").filter { it.isNotBlank() }, null, null, 0.0,
            )
        }
    }

    private suspend fun fetch(request: Request.Builder, cookie: String): JsonObject = withContext(Dispatchers.IO) {
        request.header("User-Agent", "Mozilla/5.0")
        if (cookie.isNotEmpty()) request.header("Cookie", cookie)
        try {
            client.newCall(request.build()).execute().use { response ->
                if (response.code != 200) throw MusicException("音乐服务暂时不可用。")
                Json.parseToJsonElement(response.body?.string().orEmpty()) as? JsonObject ?: throw MusicException("音乐服务暂时不可用。")
            }
        } catch (_: IOException) {
            throw MusicException("网络连接失败，请稍后再试。")
        } catch (_: kotlinx.serialization.SerializationException) {
            throw MusicException("音乐服务暂时不可用。")
        }
    }
}

/** A `name=value; name=value` cookie header, and the fields each service signs in with. */
class Cookies(header: String) {
    private val values = header.split(";").mapNotNull { pair ->
        val parts = pair.split("=", limit = 2).map { it.trim() }
        if (parts.size == 2 && parts[1].isNotEmpty()) parts[0] to parts[1] else null
    }.toMap()

    operator fun get(name: String): String? = values[name]

    /** QQ stores the account as `o0123456`; WeChat sign-ins use `wxuin` instead. */
    val qqAccount: String
        get() = (this["uin"] ?: this["wxuin"] ?: "0").dropWhile { !it.isDigit() }.dropWhile { it == '0' }.ifEmpty { "0" }
    val qqTicket: String? get() = this["qm_keyst"] ?: this["qqmusic_key"]

    /** 酷狗 writes the session either as separate cookies or packed into one `KuGoo` cookie. */
    private fun kugou(name: String): String? {
        this[name]?.let { return it }
        val packed = runCatching { URLDecoder.decode(this["KuGoo"].orEmpty(), "UTF-8") }.getOrDefault("")
        return packed.split("&").map { it.split("=", limit = 2) }.firstOrNull { it.size == 2 && it[0] == name }?.get(1)
    }
    val kugouAccount: String? get() = kugou("KugooID")?.takeIf { it != "0" }
    val kugouToken: String? get() = kugou("t")

    fun isSignedIn(to: Source): Boolean = when (to) {
        Source.NetEase -> false
        Source.Kugou -> kugouAccount != null && kugouToken != null
        Source.QQ -> qqAccount != "0" && qqTicket != null
    }
}

/** Web sessions for the services other than NetEase, kept in the app's private storage. */
object Accounts {
    private const val STORE = "external"
    private var context: Context? = null
    private val cookies = mutableStateMapOf<Source, String>()

    fun attach(context: Context) {
        if (this.context != null) return
        this.context = context.applicationContext
        val store = context.getSharedPreferences(STORE, Context.MODE_PRIVATE)
        for (source in listOf(Source.Kugou, Source.QQ)) store.getString(source.name, null)?.let { cookies[source] = it }
    }

    fun cookie(source: Source): String = cookies[source].orEmpty()
    fun isSignedIn(to: Source): Boolean = Cookies(cookie(to)).isSignedIn(to)

    fun signIn(to: Source, cookie: String) {
        context?.getSharedPreferences(STORE, Context.MODE_PRIVATE)?.edit()?.putString(to.name, cookie)?.apply()
        cookies[to] = cookie
    }

    fun signOut(of: Source) {
        context?.getSharedPreferences(STORE, Context.MODE_PRIVATE)?.edit()?.remove(of.name)?.apply()
        cookies.remove(of)
    }
}
