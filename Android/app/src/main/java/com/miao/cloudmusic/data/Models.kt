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

data class Song(
    val id: Long,
    val name: String,
    val artists: List<String>,
    val album: String?,
    val artwork: String?,
    /** Seconds. */
    val duration: Double,
) {
    val artistName: String get() = artists.joinToString(" / ")

    companion object {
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
