package app.zelefin.client.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class AccentDefaultTest {
    @Test
    fun onlySavedPeriwinkleAccentsMoveToMidnight() {
        val saved = mapOf(
            "zelefin.accent-preset-id" to "periwinkle",
            "zelefin.accent.preset.a" to "periwinkle",
            "zelefin.accent.preset.b" to "red",
            "something-else" to "periwinkle",
            "a-switch" to true,
        )
        assertEquals(
            setOf("zelefin.accent-preset-id", "zelefin.accent.preset.a"),
            AccentPreferences.keysHoldingOldDefault(saved).toSet(),
        )
        assertEquals("midnight", AccentPreferences.DEFAULT_ID)
    }
}
