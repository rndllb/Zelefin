package app.zelefin.client.ui

import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind
import app.zelefin.core.SavedSession
import org.junit.Assert.assertTrue
import org.junit.Test

class EpisodeStillTest {
    private val session = SavedSession("https://media.example.com", "token", "user", "Avery", "device")

    private fun episode(still: String?) = MediaItem(
        id = "e1", name = "Pilot", kind = MediaKind.Episode, seriesId = "show",
        primaryImageTag = still, seriesThumbImageTag = "banner",
    )

    @Test
    fun evenWithAShowBannerTheEpisodesOwnPictureComesFirst() {
        assertTrue(episodeStillCandidates(episode("still"), session).first().contains("/Items/e1/Images/Primary"))
    }

    @Test
    fun anEpisodeWithNoPictureFallsBackToTheShow() {
        assertTrue(episodeStillCandidates(episode(null), session).first().contains("/Items/show/Images/Thumb"))
    }
}
