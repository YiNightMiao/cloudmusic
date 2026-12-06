package com.miao.cloudmusic.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.FormBody
import okhttp3.OkHttpClient
import okhttp3.Request
import java.math.BigInteger
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

class MusicException(message: String) : Exception(message)

/**
 * Talks to NetEase directly with the same request encryption as the iOS app's built-in connection.
 * `cookie` holds the `MUSIC_U` session of the signed-in account, or is empty for a guest.
 */
class NetEase(cookie: String = "") {
    private val random = SecureRandom()
    private val deviceId = hex(32)
    private val nuid = hex(32)
    private val wnmcid = (1..6).map { 'a' + random.nextInt(26) }.joinToString("") + ".${System.currentTimeMillis()}.01.0"
    private val cookies = mutableMapOf<String, String>()

    init { absorb(cookie.split(";")) }

    /** The session to store after signing in, or null while signed out. */
    val session: String?
        get() = synchronized(cookies) {
            cookies["MUSIC_U"]?.takeIf { it.isNotEmpty() }?.let { token ->
                listOfNotNull("MUSIC_U=$token", cookies["__csrf"]?.let { "__csrf=$it" }).joinToString("; ")
            }
        }

    // MARK: Endpoints

    suspend fun recommendedPlaylists(limit: Int = 24): List<Playlist> =
        weapi("/api/personalized/playlist", buildJsonObject {
            put("limit", limit); put("offset", 0); put("total", true); put("n", 1000)
        }).array("result").mapNotNull(Playlist::from)

    suspend fun search(keywords: String, offset: Int = 0, limit: Int = 40): List<Song> =
        eapi("/api/cloudsearch/pc", buildJsonObject {
            put("s", keywords); put("type", 1); put("limit", limit); put("offset", offset); put("total", true)
        }).obj("result").array("songs").mapNotNull(Song::from)

    suspend fun playlistSongs(id: Long): List<Song> {
        val detail = eapi("/api/v6/playlist/detail", buildJsonObject { put("id", id); put("n", 100000); put("s", 8) })
        val ids = detail.obj("playlist").array("trackIds").mapNotNull { it.long("id") }
        // Song details are fetched in pages of 500, the most NetEase returns at once.
        return ids.chunked(500).flatMap { page ->
            val tracks = page.joinToString(",", "[", "]") { """{"id":$it}""" }
            eapi("/api/v3/song/detail", buildJsonObject { put("c", tracks) }).array("songs").mapNotNull(Song::from)
        }
    }

    /** The stream address, or null when this account may not play the song. */
    suspend fun streamUrl(id: Long, level: String = "exhigh"): String? =
        eapi("/api/song/enhance/player/url/v1", buildJsonObject {
            put("ids", "[$id]"); put("level", level); put("encodeType", "flac")
        }).array("data").firstOrNull().string("url")?.replaceFirst("http://", "https://")

    suspend fun lyrics(song: Song): List<LyricLine> {
        val body = eapi("/api/song/lyric/v1", buildJsonObject {
            put("id", song.id); put("cp", false)
            for (key in listOf("tv", "lv", "rv", "kv", "yv", "ytv", "yrv")) put(key, 0)
        })
        return LyricParser.compose(
            lrc = body.obj("lrc").string("lyric").orEmpty(),
            translation = body.obj("tlyric").string("lyric"),
            words = body.obj("yrc").string("lyric"),
            artists = song.artists,
        )
    }

    suspend fun account(): UserProfile? {
        val profile = weapi("/api/w/nuser/account/get", JsonObject(emptyMap())).obj("profile") ?: return null
        return UserProfile(
            id = profile.long("userId") ?: return null,
            nickname = profile.string("nickname").orEmpty(),
            avatar = secureArtwork(profile.string("avatarUrl")),
        )
    }

    suspend fun playlists(of: Long): List<Playlist> {
        val all = mutableListOf<Playlist>()
        while (true) {
            val page = weapi("/api/user/playlist", buildJsonObject {
                put("uid", of); put("limit", 200); put("offset", all.size); put("includeVideo", true)
            })
            val lists = page.array("playlist").mapNotNull(Playlist::from)
            all += lists
            if (lists.isEmpty() || page.bool("more") != true) return all.distinctBy { it.id }
        }
    }

    /** Starts a QR sign-in and returns its key. */
    suspend fun qrKey(): String =
        eapi("/api/login/qrcode/unikey", buildJsonObject { put("type", 3) }).string("unikey")
            ?: throw MusicException("无法获取登录二维码。")

    fun qrLink(key: String) = "https://music.163.com/login?codekey=$key"

    /** 800 expired, 801 waiting, 802 scanned, 803 signed in (the session is then stored in this client). */
    suspend fun qrStatus(key: String): Int =
        eapi("/api/login/qrcode/client/login", buildJsonObject { put("key", key); put("type", 3) })
            .long("code")?.toInt() ?: 0

    // MARK: Transport

    private suspend fun weapi(path: String, payload: JsonObject): JsonObject {
        val secret = (1..16).map { BASE62[random.nextInt(BASE62.length)] }.joinToString("")
        val first = base64(aes("AES/CBC/PKCS5Padding", payload.toString().toByteArray(), PRESET_KEY, IV))
        val params = base64(aes("AES/CBC/PKCS5Padding", first.toByteArray(), secret, IV))
        // Raw RSA of the reversed key, as the web client does.
        val encrypted = BigInteger(1, secret.reversed().toByteArray()).modPow(RSA_EXPONENT, RSA_MODULUS)
        val form = mapOf("params" to params, "encSecKey" to encrypted.toString(16).padStart(256, '0'))
        return post("https://music.163.com/weapi/" + path.removePrefix("/api/"), form, path, WEB_AGENT, web = true)
    }

    private suspend fun eapi(path: String, payload: JsonObject): JsonObject {
        val header = synchronized(cookies) {
            buildJsonObject {
                put("osver", cookies["osver"] ?: OS_VERSION)
                put("deviceId", cookies["deviceId"] ?: deviceId)
                put("os", cookies["os"] ?: OS)
                put("appver", cookies["appver"] ?: APP_VERSION)
                put("versioncode", cookies["versioncode"] ?: "140")
                put("mobilename", cookies["mobilename"] ?: "")
                put("buildver", cookies["buildver"] ?: (System.currentTimeMillis() / 1000).toString())
                put("resolution", cookies["resolution"] ?: "1920x1080")
                put("__csrf", cookies["__csrf"] ?: "")
                put("channel", cookies["channel"] ?: CHANNEL)
                put("requestId", "${System.currentTimeMillis()}_${"%04d".format(random.nextInt(1000))}")
                cookies["MUSIC_U"]?.let { put("MUSIC_U", it) }
                put("MUSIC_A", cookies["MUSIC_A"] ?: if (cookies["MUSIC_U"] == null) "" else return@buildJsonObject)
            }
        }
        val text = JsonObject(payload + ("header" to header)).toString()
        val digest = MessageDigest.getInstance("MD5").digest("nobody${path}use${text}md5forencrypt".toByteArray())
            .joinToString("") { "%02x".format(it) }
        val message = "$path-36cd479b6b5-$text-36cd479b6b5-$digest"
        val params = aes("AES/ECB/PKCS5Padding", message.toByteArray(), EAPI_KEY, null)
            .joinToString("") { "%02X".format(it) }
        return post(
            "https://interface.music.163.com/eapi/" + path.removePrefix("/api/"),
            mapOf("params" to params), path, APP_AGENT, web = false,
        )
    }

    private suspend fun post(
        url: String, form: Map<String, String>, path: String, agent: String, web: Boolean,
    ): JsonObject = withContext(Dispatchers.IO) {
        val body = FormBody.Builder().apply { form.forEach { (key, value) -> add(key, value) } }.build()
        val request = Request.Builder().url(url).post(body)
            .header("User-Agent", agent)
            .header("Cookie", cookieHeader(path))
            .apply { if (web) header("Referer", "https://music.163.com") }
            .build()
        val (status, text, received) = try {
            client.newCall(request).execute().use {
                Triple(it.code, it.body?.string().orEmpty(), it.headers("Set-Cookie"))
            }
        } catch (error: java.io.IOException) {
            throw MusicException("网络连接失败，请稍后再试。")
        }
        absorb(received)
        val json = runCatching { Json.parseToJsonElement(text) as JsonObject }.getOrNull()
            ?: throw MusicException("网易云返回了无法识别的内容。")
        val code = json.long("code")?.toInt()
        // NetEase reports these states in the body of an otherwise successful reply.
        if (code in SOFT_CODES) return@withContext json
        if (status != 200 || (code != null && code != 200)) {
            throw MusicException(json.string("message") ?: json.string("msg") ?: "网易云接口暂不可用（${code ?: status}）。")
        }
        json
    }

    private fun cookieHeader(path: String): String = synchronized(cookies) {
        val all = LinkedHashMap(cookies)
        all["__remember_me"] = "true"
        all["ntes_kaola_ad"] = "1"
        all.getOrPut("_ntes_nuid") { nuid }
        all.getOrPut("_ntes_nnid") { "$nuid,${System.currentTimeMillis()}" }
        all.getOrPut("WNMCID") { wnmcid }
        all.getOrPut("WEVNSM") { "1.0.0" }
        all.getOrPut("osver") { OS_VERSION }
        all.getOrPut("deviceId") { deviceId }
        all.getOrPut("os") { OS }
        all.getOrPut("channel") { CHANNEL }
        all.getOrPut("appver") { APP_VERSION }
        if ("login" !in path) all["NMTID"] = hex(16)
        if (all["MUSIC_U"] == null) all.getOrPut("MUSIC_A") { "" }
        all.entries.joinToString("; ") { "${encode(it.key)}=${encode(it.value)}" }
    }

    private fun absorb(headers: List<String>) = synchronized(cookies) {
        for (header in headers) {
            val pair = header.substringBefore(";")
            val name = pair.substringBefore("=", "").trim()
            if (name.isNotEmpty()) cookies[name] = pair.substringAfter("=").trim()
        }
    }

    private fun hex(count: Int): String =
        ByteArray((count + 1) / 2).also(random::nextBytes).joinToString("") { "%02x".format(it) }.take(count)

    private companion object {
        const val PRESET_KEY = "0CoJUm6Qyw8W8jud"
        const val IV = "0102030405060708"
        const val EAPI_KEY = "e82ckenh8dichen8"
        const val BASE62 = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        const val OS = "iPhone OS"
        const val OS_VERSION = "16.2"
        const val APP_VERSION = "9.0.90"
        const val CHANNEL = "distribution"
        const val APP_AGENT = "NeteaseMusic 9.0.90/5038 (iPhone; iOS 16.2; zh_CN)"
        const val WEB_AGENT =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36 Edg/124.0.0.0"
        val SOFT_CODES = setOf(201, 302, 400, 502, 800, 801, 802, 803)
        val RSA_EXPONENT = BigInteger("010001", 16)
        val RSA_MODULUS = BigInteger(
            "00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7",
            16,
        )
        val client: OkHttpClient = OkHttpClient.Builder().callTimeout(20, TimeUnit.SECONDS).build()

        fun aes(mode: String, data: ByteArray, key: String, iv: String?): ByteArray {
            val cipher = Cipher.getInstance(mode)
            val secret = SecretKeySpec(key.toByteArray(), "AES")
            if (iv == null) cipher.init(Cipher.ENCRYPT_MODE, secret)
            else cipher.init(Cipher.ENCRYPT_MODE, secret, IvParameterSpec(iv.toByteArray()))
            return cipher.doFinal(data)
        }

        fun base64(data: ByteArray): String = Base64.getEncoder().encodeToString(data)

        fun encode(text: String): String = buildString {
            for (byte in text.toByteArray()) {
                val character = byte.toInt().toChar()
                if (byte >= 0 && (character.isLetterOrDigit() || character in "-._~!$&'()*+,/:=?@")) append(character)
                else append("%%%02X".format(byte))
            }
        }
    }
}
