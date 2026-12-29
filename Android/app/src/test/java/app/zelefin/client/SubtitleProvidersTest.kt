package app.zelefin.client

import app.zelefin.client.plugins.SubtitleArchive
import app.zelefin.client.plugins.SubtitleLanguage
import app.zelefin.client.plugins.SubtitleProviders
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class SubtitleProvidersTest {
    @Test
    fun subtitleSourcesParseAndKeepTheEpisodeFile() {
        val subdl = SubtitleProviders.subDLMatches(
            """
            {"status":true,"subtitles":[
              {"release_name":"Pack","name":"pack.zip","url":"/subtitle/pack.zip","full_season":true,"season":1,"episode":1,
               "unpack_files":[
                 {"release_name":"The.Rookie.S01E01.WEBDL","name":"The.Rookie.S01E01.srt","episode":1,"season":1,"url":"/subtitle/1/e1"},
                 {"release_name":"The.Rookie.S01E02.WEBDL","name":"The.Rookie.S01E02.srt","episode":2,"season":1,"url":"/subtitle/1/e2"}
               ]}
            ]}
            """.trimIndent(),
            1,
            1,
        )
        assertEquals(listOf("The.Rookie.S01E01.WEBDL"), subdl.map { it.title })
        assertEquals("subdl|/subtitle/1/e1", subdl.first().id)

        val subsource = SubtitleProviders.subSourceMatches(
            """
            {"data":[
              {"subtitleId":11,"releaseInfo":["The.Rookie.S01E01.WEBDL"],"downloads":9,"hearingImpaired":false},
              {"subtitleId":12,"releaseInfo":["The.Rookie.S01E02.HDTV"],"downloads":40,"hearingImpaired":false}
            ]}
            """.trimIndent(),
            1,
            1,
        )
        assertEquals(listOf("subsource|11"), subsource.map { it.id })

        val unresolved = SubtitleProviders.subvaultMatches(
            """
            {"episode":{"season":1,"number":1,"title":"N/A"},"matchingSubtitles":[
              {"subtitleId":"a","version":"HDTV","completed":true,"hearingImpaired":false,"downloadUri":"/subtitles/download/a","downloadCount":3}
            ]}
            """.trimIndent(),
            1,
            1,
        )
        assertTrue(unresolved.isEmpty())

        val vault = SubtitleProviders.subvaultMatches(
            """
            {"episode":{"season":1,"number":1,"title":"Pilot"},"matchingSubtitles":[
              {"subtitleId":"a","version":"HDTV.AVS_SVA","completed":true,"hearingImpaired":false,"downloadUri":"/subtitles/download/a","downloadCount":311,"source":"Addic7ed","qualities":["720p"]}
            ]}
            """.trimIndent(),
            1,
            1,
        )
        assertEquals("HDTV.AVS_SVA 720p", vault.first().title)
        assertTrue(vault.first().detail.contains("Subvault"))
        assertEquals("PT,BR_PT", SubtitleLanguage.subDL("pt"))
        assertEquals(listOf("Portuguese", "Portuguese (Brazilian)"), SubtitleLanguage.subvault("pt"))
    }

    @Test
    fun subtitleArchiveOpensAZipAndPrefersTheEpisode() {
        val zip = ByteArrayOutputStream().use { bytes ->
            ZipOutputStream(bytes).use { out ->
                out.putNextEntry(ZipEntry("The.Rookie.S01E02.srt"))
                out.write("2\n00:00:01,000 --> 00:00:02,000\nLater\n".toByteArray())
                out.closeEntry()
                out.putNextEntry(ZipEntry("The.Rookie.S01E01.srt"))
                out.write("1\n00:00:01,000 --> 00:00:02,000\nPilot\n".toByteArray())
                out.closeEntry()
            }
            bytes.toByteArray()
        }
        val file = SubtitleArchive.subtitle(zip, 1, 1)
        assertEquals("srt", file.format)
        assertTrue(file.data.decodeToString().contains("Pilot"))
    }
}
