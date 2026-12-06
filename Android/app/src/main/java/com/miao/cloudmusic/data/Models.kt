package com.miao.cloudmusic.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

fun JsonElement?.obj(key: String): JsonObject? = (this as? JsonObject)?.get(key) as? JsonObject
fun JsonElement?.array(key: String): List<JsonElement> = ((this as? JsonObject)?.get(key) as? JsonArray).orEmpty()
fun JsonElement?.string(key: String): String? =
    ((this as? JsonObject)?.get(key) as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
fun JsonElement?.long(key: String): Long? = ((this as? JsonObject)?.get(key) as? JsonPrimitive)?.longOrNull
fun JsonElement?.double(key: String): Double? = ((this as? JsonObject)?.get(key) as? JsonPrimitive)?.doubleOrNull
fun JsonElement?.bool(key: String): Boolean? = ((this as? JsonObject)?.get(key) as? JsonPrimitive)?.booleanOrNull

/** NetEase serves artwork over http; the app only loads https. */
fun secureArtwork(raw: String?, size: Int? = null): String? {
    if (raw.isNullOrBlank()) return null
    val secure = when {
        raw.startsWith("https://") -> raw
        raw.startsWith("http://") -> "https://" + raw.removePrefix("http://")
        else -> return null
    }
    return if (size == null) secure else "$secure?param=${size}y$size"
}

/** A music service the app can search and play from. */
enum class Source(val title: String) { NetEase("网易云音乐"), Kugou("酷狗音乐"), QQ("QQ 音乐") }

data class Song(
    val id: Long,
    val name: String,
    val artists: List<String>,
    val album: String?,
    val artwork: String?,
    /** Seconds. */
    val duration: Double,
    val source: Source = Source.NetEase,
    /** The song's identifier on its own service, for songs that are not from NetEase. */
    val key: String? = null,
) {
    val artistName: String get() = artists.joinToString(" / ")

    /**
     * Whether this is the recording described: same title, same lead artist and, when both lengths
     * are known, within a few seconds of each other, which tells studio and live versions apart.
     */
    fun isRecording(name: String, artist: String, duration: Double): Boolean =
        this.name.trim().equals(name.trim(), ignoreCase = true) &&
            // Lead to lead: a guest on one track may be the lead of another with the same title.
            (artist.isBlank() || artists.firstOrNull().orEmpty().trim().equals(artist.trim(), ignoreCase = true)) &&
            (duration <= 0 || this.duration <= 0 || kotlin.math.abs(this.duration - duration) <= 3)

    companion object {
        /** A search result from another service. `key` is that service's own song identifier. */
        fun external(source: Source, key: String, name: String, artists: List<String>, album: String?, artwork: String?, duration: Double): Song {
            var hash = -0x340d631b7bdddcdbL
            for (byte in "${source.name}:$key".toByteArray()) hash = (hash xor (byte.toLong() and 0xff)) * 0x100000001b3L
            // Above every NetEase song ID, so results from different services never collide.
            return Song((hash ushr 4) or (1L shl 60), name, artists, album, artwork, duration, source, key)
        }

        fun from(json: JsonElement): Song? {
            val id = json.long("id") ?: return null
            val album = json.obj("al") ?: json.obj("album")
            return Song(
                id = id,
                name = json.string("name") ?: return null,
                artists = (json.array("ar").ifEmpty { json.array("artists") }).mapNotNull { it.string("name") },
                album = album.string("name"),
                artwork = secureArtwork(album.string("picUrl")),
                duration = (json.double("dt") ?: json.double("duration") ?: 0.0) / 1000,
            )
        }
    }
}

data class Playlist(
    val id: Long,
    val name: String,
    val artwork: String?,
    val description: String?,
    val trackCount: Int?,
    val ownerId: Long?,
) {
    companion object {
        fun from(json: JsonElement): Playlist? {
            val id = json.long("id") ?: return null
            return Playlist(
                id = id,
                name = json.string("name") ?: return null,
                artwork = secureArtwork(json.string("coverImgUrl") ?: json.string("picUrl")),
                description = json.string("description") ?: json.string("copywriter"),
                trackCount = json.long("trackCount")?.toInt(),
                ownerId = json.long("userId"),
            )
        }
    }
}

data class UserProfile(val id: Long, val nickname: String, val avatar: String?)
