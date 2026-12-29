package app.zelefin.client

import app.zelefin.client.plugins.SubtitleTiming
import app.zelefin.client.plugins.SubtitleTiming.Correction
import app.zelefin.client.plugins.SubtitleTiming.Cue
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.sin
import kotlin.random.Random

class SubtitleTimingTest {
    private val pal = 25025.0 / 24000
    private val lines = script(1)

    @Test
    fun constantLeadIsMeasuredFromMatchingLines() {
        val fix = SubtitleTiming.align(undo(lines, 1.02), lines)!!
        assertEquals(1.0, fix.scale, 0.0)
        assertEquals(1.02, fix.delay, 0.01)
        assertEquals(SubtitleTiming.IDENTITY, SubtitleTiming.align(lines, lines))
    }

    @Test
    fun frameRateMismatchOverAFullHourIsFixed() {
        val fix = SubtitleTiming.align(undo(lines, -5.0, pal), lines)!!
        assertEquals(pal, fix.scale, 0.0001)
        assertEquals(-5.0, fix.delay, 0.05)
    }

    @Test
    fun anotherLanguageIsMatchedByRhythm() {
        val other = undo(lines, 7.0, 1 / pal).filterIndexed { i, _ -> i % 6 != 0 }
            .mapIndexed { i, cue -> cue.copy(text = "autre ligne $i") }
        val fix = SubtitleTiming.align(other, lines)!!
        assertEquals(1 / pal, fix.scale, 0.0002)
        assertEquals(7.0, fix.delay, 0.15)
    }

    @Test
    fun unrelatedSubtitleIsLeftAlone() {
        val other = script(2)
        assertNull(SubtitleTiming.align(other, lines))
        assertNull(SubtitleTiming.alignToSpeech(other, windows(lines)))
        assertNull(SubtitleTiming.align(other + Cue(90_000.0, 90_001.0, ""), lines))
    }

    @Test
    fun speechRecoversAShiftAndAFrameRate() {
        val heard = windows(lines)
        val shift = SubtitleTiming.alignToSpeech(undo(lines, 1.5), heard)!!
        assertEquals(1.5, shift.delay, 0.15)
        assertEquals(1.0, shift.scale, 0.0)
        val drift = SubtitleTiming.alignToSpeech(undo(lines, -3.0, pal), heard)!!
        assertEquals(pal, drift.scale, 0.0001)
        assertEquals(-3.0, drift.delay, 0.15)
    }

    @Test
    fun syllablesStandOutFromASteadyTone() {
        // A steady tone throughout, with a pulsing one from 10 to 20 seconds.
        val rate = SubtitleTiming.SAMPLE_RATE
        val samples = ShortArray(rate * 30) { i ->
            val t = i.toDouble() / rate
            val pulse = if (t >= 10 && t < 20) 8000 * max(0.0, sin(2 * PI * 4 * t)) * sin(2 * PI * 1100 * t) else 0.0
            (2000 * sin(2 * PI * 700 * t) + pulse).toInt().toShort()
        }
        val envelope = SubtitleTiming.envelope(samples)
        assertEquals(600, envelope.size)
        assertTrue((220 until 380).sumOf { envelope[it] } > 80)
        assertTrue((20 until 180).sumOf { envelope[it] } < 0)
    }

    @Test
    fun rewriteMovesOnlyTimesAndKeepsTheEncoding() {
        fun file(times: String) = "1\r\n$times\r\nCafé at 12:30.50\r\n\r\n".toByteArray(Charsets.ISO_8859_1)
        val moved = SubtitleTiming.rewrite(file("00:00:58,900 --> 00:01:02,000"), Correction(1.1, 1.0))
        assertArrayEquals(file("00:01:00,000 --> 00:01:03,100"), moved)
    }

    @Test
    fun vttAndAssRoundTripInAnyLocale() {
        val before = Locale.getDefault()
        Locale.setDefault(Locale.GERMANY)
        try {
            val vtt = "WEBVTT\n\n01:02.000 --> 01:04.000 align:start\nHello there\n".toByteArray()
            val movedVtt = SubtitleTiming.rewrite(vtt, Correction(2.0, 1.0))
            assertEquals(listOf(Cue(64.0, 66.0, "hello there")), SubtitleTiming.cues(movedVtt))
            val ass = "[Events]\nDialogue: 0,0:00:59.50,0:01:01.00,Default,,0,0,0,,{\\i1}Hello,\\Nthere\n".toByteArray()
            val movedAss = SubtitleTiming.rewrite(ass, Correction(0.5, 1.0))
            assertTrue(movedAss.decodeToString().contains("Dialogue: 0,0:01:00.00,0:01:01.50,Default"))
            assertEquals(listOf(Cue(60.0, 61.5, "hello there")), SubtitleTiming.cues(movedAss))
        } finally {
            Locale.setDefault(before)
        }
    }

    /** An hour of irregular dialogue. */
    private fun script(seed: Int): List<Cue> {
        val random = Random(seed)
        val cues = ArrayList<Cue>()
        var time = 120.0
        while (time < 3600) {
            val length = 1 + random.nextDouble() * 3
            cues += Cue(time, time + length, "script $seed line ${cues.size}")
            time += length + 0.2 + random.nextDouble() * random.nextDouble() * 14
        }
        return cues
    }

    /** The lines that [delay] and [scale] put back in place. */
    private fun undo(cues: List<Cue>, delay: Double, scale: Double = 1.0) =
        cues.map { it.copy(start = (it.start - delay) / scale, end = (it.end - delay) / scale) }

    private fun windows(cues: List<Cue>) = SubtitleTiming.listeningStarts(cues).map { start ->
        val near = cues.filter { it.end > start && it.start < start + 30 }
        val raw = DoubleArray(600) { i ->
            val t = start + i / 20.0
            if (near.any { it.start <= t && t < it.end }) 1.0 else 0.0
        }
        val mean = raw.average()
        SubtitleTiming.SpeechWindow(start, DoubleArray(600) { raw[it] - mean })
    }
}
