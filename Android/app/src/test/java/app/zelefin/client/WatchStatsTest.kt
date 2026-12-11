package app.zelefin.client

import java.time.Instant
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WatchStatsTest {
    private val zone = ZoneId.of("UTC")
    private val now = Instant.parse("2026-12-10T12:00:00Z")
    private fun ago(days: Long, hour: Int = 20) =
        now.atZone(zone).toLocalDate().minusDays(days).atTime(hour, 0).atZone(zone).toInstant()

    private fun rec(id: String, ep: Boolean, at: Instant?, plays: Int = 1, mins: Int = 60, series: String? = null, genres: List<String> = listOf("Drama"), year: Int = 1994) =
        WatchRecord(id, id, ep, series, series, mins * 60.0, at, plays, genres, year,
            listOf(WatchPerson("d1", "Dir", true), WatchPerson("a1", "Actor", false)))

    private val records = listOf(
        rec("e1", true, ago(1), series = "S1"), rec("e2", true, ago(2), series = "S1"), rec("e3", true, ago(3), series = "S1"),
        rec("m1", false, ago(3), mins = 120, plays = 3),
        rec("old", false, ago(100), mins = 90),
        rec("none", false, null),
    )

    @Test fun week() {
        val s = WatchStatsEngine.summary(records, WatchLibraryTotals(10, 5, 50, 2), WatchPeriod.Week, now, zone)
        assertEquals(3, s.episodes); assertEquals(1, s.movies); assertEquals(1, s.shows)
        assertEquals(5 * 3600.0, s.seconds, 0.1)   // 3x60m + 120m; rewatch not multiplied outside All Time
        assertEquals(7, s.chart.size)
        assertEquals(3, s.habits.longestStreak)     // days 1,2,3 ago
        assertEquals("Evening", s.habits.favouriteDayPart)
        assertEquals("S1", s.topShows.first().name)
        assertEquals("Actor", s.topActors.first().name); assertEquals("Dir", s.topDirectors.first().name)
        assertEquals("Drama", s.topGenres.first().name)
        assertEquals(1990, s.taste.decades.first().id.toInt())
        assertNotNull(s.taste.summary)
        assertEquals(listOf("m1"), s.onRepeat.map { it.id })
        assertEquals(3, s.library.moviesWatched)
    }

    @Test fun allTimeCountsRewatches() {
        val s = WatchStatsEngine.summary(records, WatchLibraryTotals(), WatchPeriod.All, now, zone)
        // 3*60 + 120*3 + 90 + 60(no date) = 690 min
        assertEquals(690 * 60.0, s.seconds, 0.1)
        assertTrue(s.chart.isNotEmpty())
        assertEquals(null, s.changeVersusPrevious as Any?)
    }

    @Test fun monthExcludesOld() {
        val s = WatchStatsEngine.summary(records, WatchLibraryTotals(), WatchPeriod.Month, now, zone)
        assertEquals(1, s.movies); assertEquals(30, s.chart.size)
    }

    @Test fun emptyWindow() {
        val s = WatchStatsEngine.summary(emptyList(), WatchLibraryTotals(), WatchPeriod.Year, now, zone)
        assertTrue(s.isEmpty); assertEquals(12, s.chart.size)
    }
}
