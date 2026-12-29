package app.zelefin.client.plugins

import java.io.ByteArrayInputStream
import java.util.zip.ZipInputStream

data class SubtitleFile(val data: ByteArray, val format: String)

/** A subtitle pulled out of a download, which may be the file itself or a zip of several files. */
object SubtitleArchive {
    private val formats = setOf("srt", "vtt", "ass", "ssa")

    fun subtitle(data: ByteArray, season: Int?, episode: Int?): SubtitleFile {
        if (data.size >= 2 && data[0] == 0x50.toByte() && data[1] == 0x4B.toByte()) {
            val files = entries(data).filter { it.first.substringAfterLast('.', "").lowercase() in formats }
            val picked = pick(files, season, episode)
                ?: throw IllegalArgumentException("That download had no subtitle file Zelefin can play.")
            return file(picked.second, picked.first)
        }
        return file(data, null)
    }

    private fun file(data: ByteArray, name: String?): SubtitleFile {
        require(data.isNotEmpty() && data.size < 5_000_000) {
            "That isn't a subtitle file Zelefin can play. Use SRT, VTT or ASS."
        }
        val named = name?.substringAfterLast('.', "")?.lowercase().orEmpty()
        val format = if (named in formats) named else sniff(data)
        require(format != null) { "That isn't a subtitle file Zelefin can play. Use SRT, VTT or ASS." }
        return SubtitleFile(data, format)
    }

    private fun sniff(data: ByteArray): String? {
        val text = data.decodeToString(0, minOf(data.size, 400))
        return when {
            text.contains("WEBVTT") -> "vtt"
            text.contains("[Script Info]") || text.contains("Dialogue:") -> "ass"
            text.contains("-->") -> "srt"
            else -> null
        }
    }

    private fun pick(files: List<Pair<String, ByteArray>>, season: Int?, episode: Int?): Pair<String, ByteArray>? {
        if (files.isEmpty()) return null
        if (season != null && episode != null) {
            val tags = listOf("s%02de%02d".format(season, episode), "%dx%02d".format(season, episode))
            files.firstOrNull { file -> tags.any { file.first.lowercase().contains(it) } }?.let { return it }
        }
        return files.maxByOrNull { it.second.size }
    }

    fun entries(data: ByteArray): List<Pair<String, ByteArray>> {
        val files = mutableListOf<Pair<String, ByteArray>>()
        ZipInputStream(ByteArrayInputStream(data)).use { zip ->
            while (true) {
                val entry = zip.nextEntry ?: break
                val name = entry.name
                if (!entry.isDirectory && !name.startsWith("__MACOSX")) {
                    val bytes = zip.readBytes()
                    if (bytes.size < 5_000_000) files += name to bytes
                }
                zip.closeEntry()
            }
        }
        return files
    }
}
