package app.zelefin.client.release

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReleaseFeedTest {
    private fun asset(abi: String, digest: String = "\"sha256:AB$abi\"") =
        """{"name":"Zelefin-1-$abi.apk","size":5,"digest":$digest,"browser_download_url":"https://github.com/x/$abi.apk"}"""
    private fun release(tag: String, vararg assets: String, extra: String = "") =
        """{"tag_name":"$tag","draft":false,"prerelease":false,"body":"## New\n- **One** [link](https://x)",$extra"assets":[${assets.joinToString()}]}"""

    @Test
    fun picksTheHighestBuildAndThisDevicesApk() {
        val json = "[${release("android-v1.2.0-28", asset("arm64-v8a"), asset("universal"))},${release("android-v1.3.0-30", asset("universal"), asset("arm64-v8a"))},${release("ios-v9-99", asset("universal"))}]"
        val found = ReleaseFeed.newest(json, 25, listOf("arm64-v8a", "armeabi-v7a"))!!
        assertEquals(30, found.code)
        assertEquals("https://github.com/x/arm64-v8a.apk", found.apkUrl)
        assertEquals("abarm64-v8a", found.sha256)
        assertEquals("New\n• One link", found.notes)
        assertNull(ReleaseFeed.newest(json, 30, listOf("arm64-v8a")))
    }

    @Test
    fun fallsBackToUniversalAndSkipsWhatCantBeChecked() {
        assertEquals("https://github.com/x/universal.apk", ReleaseFeed.newest("[${release("android-v1-9", asset("universal"))}]", 1, listOf("riscv64"))!!.apkUrl)
        assertNull(ReleaseFeed.newest("[${release("android-v1-9", asset("universal", "null"))}]", 1, listOf("arm64-v8a")))
    }

    @Test
    fun countsEachDeviceOncePerDayAndMonth() {
        val day = LocalDate.of(2026, 12, 30)
        assertEquals(UsageTally(1, day = true, month = true, isNew = true), UsageTally.of(1, null, day))
        assertEquals(UsageTally(2, day = false, month = false, isNew = false), UsageTally.of(2, day, day))
        assertEquals(UsageTally(1, day = true, month = false, isNew = false), UsageTally.of(1, day.minusDays(1), day))
        assertEquals(UsageTally(1, day = true, month = true, isNew = false), UsageTally.of(1, day, LocalDate.of(2027, 1, 1)))
        assertEquals("Samsung SM-S938B", UsageCounts.deviceName("samsung", "SM-S938B"))
        assertEquals("OnePlus 13", UsageCounts.deviceName("OnePlus", "OnePlus 13"))
    }
}
