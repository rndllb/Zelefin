package app.zelefin.client

import app.zelefin.client.plugins.OpenSubtitlesMatch
import app.zelefin.client.plugins.RemoteSubtitle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OpenSubtitlesMatchTest {
    @Test
    fun movieHashUsesTheOpenSubtitlesChecksum() {
        val zeros = ByteArray(OpenSubtitlesMatch.chunkSize)
        assertEquals("0000000000020000", OpenSubtitlesMatch.movieHash(131_072uL, zeros, zeros))
        val head = ByteArray(OpenSubtitlesMatch.chunkSize) { ((it * 3 + 1) % 256).toByte() }
        val tail = ByteArray(OpenSubtitlesMatch.chunkSize) { ((it * 5 + 7) % 256).toByte() }
        assertEquals("1f20202020220000", OpenSubtitlesMatch.movieHash(131_072uL, head, tail))
        assertNull(OpenSubtitlesMatch.movieHash(1000uL, zeros, zeros))
    }

    @Test
    fun subtitleSearchPutsTheFileMatchAndPopularReleasesFirst() {
        val file = "The Rookie - S01E01 - Pilot WEBDL-1080p.mkv"
        val ranked = OpenSubtitlesMatch.ranked(
            listOf(
                subtitle("hdtv", "The.Rookie.S01E01.HDTV.x264-SVA", downloads = 900),
                subtitle("hdtv2", "The.Rookie.S01E01.HDTV.x264-OTHER", downloads = 40),
                subtitle("web", "The.Rookie.S01E01.WEBDL-1080p", downloads = 12),
                subtitle("hash", "The.Rookie.S01E01.WEBDL-1080p", downloads = 4, hash = true),
            ),
            file,
        )
        assertEquals(listOf("hash", "web", "hdtv", "hdtv2"), ranked.map { it.id })
        assertTrue(ranked[1].detail.contains("Likely match"))
        assertFalse(ranked[2].detail.contains("Likely match"))
    }

    private fun subtitle(id: String, name: String, downloads: Int, hash: Boolean = false) = RemoteSubtitle(
        id = id,
        name = name,
        providerName = null,
        language = null,
        format = null,
        author = null,
        comment = null,
        dateCreated = null,
        communityRating = null,
        frameRate = null,
        downloadCount = downloads,
        isHashMatch = hash,
        isAiTranslated = null,
        isMachineTranslated = null,
        isForced = null,
        isHearingImpaired = null,
    )
}
