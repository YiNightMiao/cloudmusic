package com.miao.cloudmusic.data

import java.text.Normalizer
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

data class LyricWord(val start: Double, val duration: Double, val text: String)

enum class VocalPart { First, Second, Together }

data class LyricLine(
    val time: Double,
    val text: String,
    val translation: String? = null,
    val words: List<LyricWord> = emptyList(),
    val vocalPart: VocalPart? = null,
) {
    /**
     * Word timings for the karaoke sweep. Lines without a word-level track are split at punctuation,
     * with a short rest after each phrase so the sweep waits where the singer breathes.
     */
    fun segments(estimatedDuration: Double): List<LyricWord> {
        if (words.isNotEmpty()) return words
        val phrases = mutableListOf<String>()
        val phrase = StringBuilder()
        var endsPhrase = false
        for (character in text) {
            val pause = character in BREAKS || character == '\n'
            if (endsPhrase && !pause && !character.isWhitespace()) {
                phrases += phrase.toString()
                phrase.clear()
                endsPhrase = false
            }
            phrase.append(character)
            endsPhrase = endsPhrase || pause
        }
        if (phrase.isNotEmpty()) phrases += phrase.toString()
        val pauses = max(0, phrases.size - 1)
        val pauseLength = min(0.28, estimatedDuration * 0.24 / max(1, pauses))
        val sung = estimatedDuration - pauses * pauseLength
        val total = max(1, text.length).toDouble()
        var start = time
        return phrases.map {
            val duration = sung * it.length / total
            LyricWord(start, duration, it).also { start += duration + pauseLength }
        }
    }

    companion object {
        private const val BREAKS = "，。、？！；,.?!;…—"

        fun activeIndex(lines: List<LyricLine>, time: Double): Int? {
            // The media clock may round a seek to a nearby audio sample.
            val position = time + 0.0005
            var lower = 0
            var upper = lines.size
            while (lower < upper) {
                val middle = (lower + upper) / 2
                if (lines[middle].time <= position) lower = middle + 1 else upper = middle
            }
            return if (lower > 0) lower - 1 else null
        }
    }
}

object LyricParser {
    private val wordLine = Regex("""^\[(\d+),(\d+)]""")
    private val word = Regex("""\((\d+),(\d+),\d+\)(.*?)(?=\(\d+,\d+,\d+\)|$)""")
    private val timestamp = Regex("""\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?]""")
    private val offsetTag = Regex("""\[offset:([+-]?\d+)]""", RegexOption.IGNORE_CASE)

    fun compose(lrc: String, translation: String?, words: String?, artists: List<String> = emptyList()): List<LyricLine> {
        val timed = parseWords(words.orEmpty())
        val plain = parse(lrc)
        val duet = Duet.of(artists)
        var lines = when {
            duet == null -> timed.ifEmpty { plain }
            timed.isEmpty() -> duet.tagged(plain)
            else -> {
                val taggedTimed = duet.tagged(timed)
                val taggedPlain = duet.tagged(plain)
                // When only the line-level track marks the singers, each timed line takes the part
                // of the plain line sung closest to it.
                if (taggedTimed.any { it.vocalPart != null } || taggedPlain.none { it.vocalPart != null }) taggedTimed
                else taggedTimed.map { row ->
                    val nearest = taggedPlain.minByOrNull { abs(it.time - row.time) }
                    row.copy(vocalPart = nearest?.takeIf { abs(it.time - row.time) < 1.0 }?.vocalPart)
                }
            }
        }
        if (lines.isEmpty()) return lines
        val translated = parse(translation.orEmpty()).let { duet?.tagged(it) ?: it }
            .filter { it.text.isNotBlank() && it.text.trim() != "//" }
        if (translated.isEmpty()) return lines
        val result = lines.toMutableList()
        val gaps = DoubleArray(result.size) { Double.POSITIVE_INFINITY }
        var next = 0
        for (line in translated) {
            while (next + 1 < result.size &&
                abs(result[next + 1].time - line.time) <= abs(result[next].time - line.time)
            ) next++
            val gap = abs(result[next].time - line.time)
            if (gap < 0.6 && gap < gaps[next]) {
                gaps[next] = gap
                result[next] = result[next].copy(translation = line.text)
            }
        }
        lines = result
        return lines
    }

    fun parseWords(text: String): List<LyricLine> = text.lines().mapNotNull { raw ->
        val line = raw.trim()
        val head = wordLine.find(line) ?: return@mapNotNull null
        val words = word.findAll(line, head.range.last + 1).map {
            LyricWord(it.groupValues[1].toDouble() / 1000, it.groupValues[2].toDouble() / 1000, it.groupValues[3])
        }.toList()
        val content = words.joinToString("") { it.text }
        if (content.isBlank()) null else LyricLine(head.groupValues[1].toDouble() / 1000, content, words = words)
    }.sortedBy { it.time }

    fun parse(text: String): List<LyricLine> {
        val offset = (offsetTag.find(text)?.groupValues?.get(1)?.toDoubleOrNull() ?: 0.0) / 1000
        val lines = mutableListOf<Pair<Double, String>>()
        for (raw in text.lines()) {
            val matches = timestamp.findAll(raw).toList()
            val last = matches.lastOrNull() ?: continue
            val content = raw.substring(last.range.last + 1).trim()
            if (content.isEmpty()) continue
            for (match in matches) {
                val fraction = match.groupValues[3].takeIf { it.isNotEmpty() }?.let { "0.$it".toDouble() } ?: 0.0
                val time = match.groupValues[1].toDouble() * 60 + match.groupValues[2].toDouble() + fraction + offset
                lines += max(0.0, time) to content
            }
        }
        // Lines can share a timestamp. Merge them so each time appears once.
        return lines.groupBy({ it.first }, { it.second }).toSortedMap()
            .map { (time, texts) -> LyricLine(time, texts.joinToString("\n")) }
    }

    /** NetEase marks who sings a passage with a line such as `(Justin Bieber)` before it. */
    private class Duet(val first: String, val second: String) {
        fun tagged(lines: List<LyricLine>): List<LyricLine> {
            var active: VocalPart? = null
            var pending: VocalPart? = null
            return lines.mapNotNull { line ->
                val sections = line.text.split("\n")
                val sung = mutableListOf<String>()
                for (section in sections) {
                    val next = cue(section)
                    if (next != null) pending = next
                    else {
                        if (sung.isEmpty() && pending != null) {
                            active = pending
                            pending = null
                        }
                        sung += section
                    }
                }
                if (sung.isEmpty()) return@mapNotNull null
                val row = if (sung.size == sections.size) line else LyricLine(line.time, sung.joinToString("\n"))
                row.copy(vocalPart = active)
            }
        }

        private fun cue(marker: String): VocalPart? {
            val label = normalized(marker)
            val bracketed = (label.startsWith("(") && label.endsWith(")")) || (label.startsWith("[") && label.endsWith("]"))
            if (!bracketed || label.length < 2) return null
            val name = label.substring(1, label.length - 1).trim()
            if (name == first) return VocalPart.First
            if (name == second) return VocalPart.Second
            val shared = name.indices.any { index ->
                if (name[index] !in "&+/、") return@any false
                val left = name.substring(0, index).trim()
                val right = name.substring(index + 1).trim()
                (left == first && right == second) || (left == second && right == first)
            }
            return if (shared) VocalPart.Together else null
        }

        companion object {
            fun of(artists: List<String>): Duet? {
                val names = artists.map(::normalized)
                if (names.size != 2 || names.any { it.isEmpty() } || names[0] == names[1]) return null
                return Duet(names[0], names[1])
            }

            fun normalized(text: String): String =
                Normalizer.normalize(text, Normalizer.Form.NFKC).lowercase().split(Regex("\\s+"))
                    .filter { it.isNotEmpty() }.joinToString(" ")
        }
    }
}
