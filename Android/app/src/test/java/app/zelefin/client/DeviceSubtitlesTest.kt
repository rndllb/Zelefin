package app.zelefin.client

import app.zelefin.client.plugins.DeviceSubtitles
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DeviceSubtitlesTest {
    private fun ending(text: String) = DeviceSubtitles.earlyEnd(text.toByteArray(), 5460.0)

    @Test
    fun flagsOnlySubtitlesThatStopFarTooEarly() {
        assertEquals(1305.0, ending("1\n00:21:42,797 --> 00:21:45,466\nHi"))
        assertEquals(1305.0, ending("WEBVTT\n\n21:42.797 --> 21:45.466\nHi"))
        assertEquals(1305.0, ending("Dialogue: 0,0:21:42.79,0:21:45.46,Default,,0,0,0,,Hi"))
        assertNull(ending("1\r\n01:24:00,000 --> 01:24:03,000\r\nBye"))
        assertNull(ending("not a subtitle"))
    }
}
