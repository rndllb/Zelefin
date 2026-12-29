package app.zelefin.client.plugins

import java.io.ByteArrayOutputStream
import java.util.Locale
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Lines a saved subtitle up with the title it is played against. `SubtitleTiming.swift` on Apple does
 * the same sums, so keep the two in step.
 */
object SubtitleTiming {
    /** [text] is lowercased letters and digits only, without tags or sound descriptions. */
    data class Cue(val start: Double, val end: Double, val text: String)

    /** [delay] is added after scaling, and a positive one moves the subtitle later. */
    data class Correction(val delay: Double, val scale: Double) {
        val isIdentity: Boolean get() = delay == 0.0 && scale == 1.0
        fun apply(time: Double): Double = max(0.0, delay + scale * time)
    }

    /** How much speech there seems to be in one stretch of the audio, [RATE] values a second. */
    class SpeechWindow(val start: Double, val envelope: DoubleArray)

    val IDENTITY = Correction(0.0, 1.0)
    const val SAMPLE_RATE = 8000
    const val WINDOW_LENGTH = 30.0
    private const val RATE = 20.0
    private const val REACH = 600 // frames either way: 30 seconds

    /** Subtitles are often timed for a PAL or film release of the same title. */
    private val rateFixes = listOf(25025.0 / 24000, 24000.0 / 25025, 25.0 / 24, 24.0 / 25, 1001.0 / 1000, 1000.0 / 1001)

    // Against another subtitle

    /**
     * Null when the two files do not agree closely enough to move anything. A file that is already in
     * time gets [IDENTITY].
     */
    fun align(downloaded: List<Cue>, reference: List<Cue>): Correction? {
        if (downloaded.size < 12 || reference.size < 12) return null
        val found = fromWords(downloaded, reference) ?: fromPattern(downloaded, reference) ?: return null
        return if (found.scale == 1.0 && abs(found.delay) < 0.1) IDENTITY else found
    }

    private class Anchor(val x: Double, val y: Double)

    private fun miss(anchor: Anchor, fit: Correction) = anchor.y - (fit.delay + fit.scale * anchor.x)

    private fun unique(cues: List<Cue>): Map<String, Double> {
        val seen = HashMap<String, Double>()
        val repeated = HashSet<String>()
        for (cue in cues) {
            if (cue.text.length < 10) continue
            if (seen.put(cue.text, cue.start) != null) repeated += cue.text
        }
        return seen - repeated
    }

    /** Lines that appear word for word once in each file. */
    private fun fromWords(downloaded: List<Cue>, reference: List<Cue>): Correction? {
        val theirs = unique(reference)
        val anchors = unique(downloaded).mapNotNull { (key, x) -> theirs[key]?.let { Anchor(x, it) } }.sortedBy { it.x }
        if (anchors.size < 8) return null

        // Try the shift of a spread of lines, and the drift between pairs of them.
        val spread = min(20, anchors.size)
        val picks = List(spread) { anchors[it * anchors.size / spread] }
        var best = IDENTITY
        var bestSupport = 0
        fun consider(fit: Correction) {
            val count = anchors.count { abs(miss(it, fit)) <= 0.6 }
            if (count > bestSupport) {
                best = fit
                bestSupport = count
            }
        }
        picks.forEach { consider(Correction(it.y - it.x, 1.0)) }
        if (bestSupport < anchors.size * 9 / 10) {
            picks.forEachIndexed { i, a ->
                for (b in picks.drop(i + 1)) {
                    if (b.x - a.x <= 60) continue
                    val scale = (b.y - a.y) / (b.x - a.x)
                    if (scale in 0.94..1.06) consider(Correction(a.y - scale * a.x, scale))
                }
            }
        }
        if (bestSupport < 8) return null

        var fit = best
        var inliers = emptyList<Anchor>()
        for (tolerance in listOf(1.0, 0.5, 0.5)) {
            val current = fit
            inliers = anchors.filter { abs(miss(it, current)) <= tolerance }
            if (inliers.size < 8) return null
            fit = leastSquares(inliers)
        }
        if (inliers.size * 10 < anchors.size * 6 || fit.scale !in 0.94..1.06 || abs(fit.delay) > 120) return null
        if (abs(fit.scale - 1) * (inliers.last().x - inliers.first().x) < 0.25) {
            fit = Correction(median(inliers.map { it.y - it.x }), 1.0)
        }
        return fit
    }

    private fun leastSquares(anchors: List<Anchor>): Correction {
        val mx = anchors.sumOf { it.x } / anchors.size
        val my = anchors.sumOf { it.y } / anchors.size
        val xx = anchors.sumOf { (it.x - mx) * (it.x - mx) }
        val xy = anchors.sumOf { (it.x - mx) * (it.y - my) }
        val scale = if (xx > 1) xy / xx else 1.0
        return Correction(my - scale * mx, scale)
    }

    /** For another language or wording: when lines start follows the same rhythm. */
    private fun fromPattern(downloaded: List<Cue>, reference: List<Cue>): Correction? {
        val reach = 600 // tenths of a second either way
        val starts = DoubleArray(reference.size) { reference[it].start }
        var chosen = IDENTITY
        var most = 0
        var rivalOfMost = 0
        for (scale in listOf(1.0) + rateFixes) {
            val votes = IntArray(2 * reach + 10)
            var low = 0
            for (cue in downloaded) {
                val t = cue.start * scale
                while (low < starts.size && starts[low] < t - 60) low++
                var i = low
                while (i < starts.size && starts[i] <= t + 60) {
                    votes[floor((starts[i] - t) * 10).toInt() + reach]++
                    i++
                }
            }
            // Count half a second around each bin.
            var running = votes[0] + votes[1]
            val sums = IntArray(2 * reach + 1)
            var peak = 0
            for (bin in sums.indices) {
                running += votes[bin + 2]
                if (bin >= 3) running -= votes[bin - 3]
                sums[bin] = running
                if (running > sums[peak]) peak = bin
            }
            if (sums[peak] > most * 1.1) {
                chosen = Correction((peak - reach) / 10.0 + 0.05, scale)
                most = sums[peak]
                rivalOfMost = sums.indices.filter { abs(it - peak) > 20 }.maxOf { sums[it] }
            }
        }
        if (most < 15 || most < rivalOfMost * 1.5) return null

        // Settle on the exact shift, and the exact drift.
        var fit = chosen
        repeat(3) { pass ->
            val near = ArrayList<Anchor>()
            var low = 0
            for (cue in downloaded) {
                val t = fit.delay + fit.scale * cue.start
                while (low < starts.size && starts[low] < t - 0.4) low++
                var i = low
                var closest: Double? = null
                while (i < starts.size && starts[i] <= t + 0.4) {
                    if (closest == null || abs(starts[i] - t) < abs(closest - t)) closest = starts[i]
                    i++
                }
                if (closest != null) near += Anchor(cue.start, closest)
            }
            if (near.size < 12) return null
            val current = fit
            val flat = Correction(current.delay + median(near.map { miss(it, current) }), current.scale)
            val free = leastSquares(near)
            val drift = abs(free.scale - current.scale) * (near.last().x - near.first().x)
            fit = if (pass > 0 && drift > 0.25 && abs(free.scale - chosen.scale) < 0.003) free else flat
        }
        return fit.takeIf { correlation(downloaded, reference, it) >= 0.4 }
    }

    /** How well the times something is on screen overlap, from -1 to 1. */
    private fun correlation(downloaded: List<Cue>, reference: List<Cue>, fit: Correction): Double {
        val start = max(reference.first().start, fit.apply(downloaded.first().start))
        val end = min(reference.last().end, fit.apply(downloaded.last().end))
        if (end - start <= 30) return 0.0
        val count = ((end - start) * 10).toInt()
        fun bits(cues: List<Cue>, how: Correction) = BooleanArray(count).also { bits ->
            for (cue in cues) {
                val a = max(0, ((how.apply(cue.start) - start) * 10).toInt())
                val b = min(count, ((how.apply(cue.end) - start) * 10).toInt())
                for (i in a until b) bits[i] = true
            }
        }
        val left = bits(reference, IDENTITY)
        val right = bits(downloaded, fit)
        var a = 0.0
        var b = 0.0
        var both = 0.0
        for (i in 0 until count) {
            if (left[i]) a++
            if (right[i]) {
                b++
                if (left[i]) both++
            }
        }
        val n = count.toDouble()
        val spread = sqrt(a * (n - a) * b * (n - b))
        return if (spread > 0) (both * n - a * b) / spread else 0.0
    }

    // Against the audio

    /** Where to listen: one good stretch of dialogue in each part of the subtitle. */
    fun listeningStarts(cues: List<Cue>): List<Double> {
        if (cues.isEmpty()) return emptyList()
        val first = cues.first().start
        val span = cues.last().end - first
        if (span < 4 * WINDOW_LENGTH) return emptyList()
        val count = if (span >= 8 * 45) 8 else max(4, (span / 45).toInt())
        val part = span / count
        var index = 0
        return List(count) { number ->
            val from = first + part * number
            while (index < cues.size && cues[index].start < from) index++
            var bestStart = from
            var bestScore = Double.NEGATIVE_INFINITY
            var start = from
            while (start + WINDOW_LENGTH <= from + part + 0.001 || start == from) {
                var spoken = 0.0
                var lines = 0.0
                var i = index
                while (i < cues.size && cues[i].start < start + WINDOW_LENGTH) {
                    if (cues[i].start >= start) {
                        spoken += min(cues[i].end, start + WINDOW_LENGTH) - cues[i].start
                        lines++
                    }
                    i++
                }
                // Several lines with quiet between them say the most.
                val score = min(lines, 6.0) - abs(spoken / WINDOW_LENGTH - 0.55) * 20
                if (score > bestScore) {
                    bestScore = score
                    bestStart = start
                }
                start += 10
            }
            bestStart.roundToInt().toDouble()
        }
    }

    /** Speech pulses at the pace of syllables, while music and effects mostly hold a level. */
    fun envelope(samples: ShortArray): DoubleArray {
        val step = SAMPLE_RATE / RATE.toInt()
        val count = samples.size / step
        if (count <= 20) return DoubleArray(0)
        val high1 = Biquad(true, 350.0)
        val high2 = Biquad(true, 350.0)
        val low = Biquad(false, 2500.0)
        val level = DoubleArray(count) { frame ->
            var sum = 0.0
            for (i in frame * step until (frame + 1) * step) {
                val v = low.run(high2.run(high1.run(samples[i] / 32768.0)))
                sum += v * v
            }
            sqrt(sum / step)
        }
        val floor = level.average() * 0.05 + 0.0001
        val loudness = DoubleArray(count) { ln(level[it] + floor) }
        val pulse = DoubleArray(count) { if (it == 0) 0.0 else min(1.5, abs(loudness[it] - loudness[it - 1])) }
        val a = normalized(smoothed(pulse, 10))
        val b = normalized(smoothed(loudness, 5))
        return normalized(DoubleArray(count) { a[it] + 0.5 * b[it] })
    }

    private class Biquad(highPass: Boolean, cutoff: Double) {
        private val w = 2 * PI * cutoff / SAMPLE_RATE
        private val c = cos(w)
        private val alpha = sin(w) / (2 * 0.7071)
        private val a0 = 1 + alpha
        private val b0 = (if (highPass) (1 + c) / 2 else (1 - c) / 2) / a0
        private val b1 = (if (highPass) -(1 + c) else 1 - c) / a0
        private val a1 = -2 * c / a0
        private val a2 = (1 - alpha) / a0
        private var x1 = 0.0
        private var x2 = 0.0
        private var y1 = 0.0
        private var y2 = 0.0

        fun run(x: Double): Double {
            val y = b0 * x + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = x
            y2 = y1
            y1 = y
            return y
        }
    }

    private fun smoothed(values: DoubleArray, width: Int) = DoubleArray(values.size) { i ->
        val from = max(0, i - width / 2)
        val to = min(values.size, i - width / 2 + width)
        var sum = 0.0
        for (j in from until to) sum += values[j]
        sum / (to - from)
    }

    private fun normalized(values: DoubleArray): DoubleArray {
        val mean = values.average()
        val spread = sqrt(values.sumOf { (it - mean) * (it - mean) } / values.size)
        if (spread <= 1e-9) return DoubleArray(values.size)
        val clipped = DoubleArray(values.size) { ((values[it] - mean) / spread).coerceIn(-2.0, 2.0) }
        val again = clipped.average()
        return DoubleArray(values.size) { clipped[it] - again }
    }

    /** [weakest] is the weaker of two interleaved halves, so one lucky stretch can't carry the rest. */
    private class Fit(val scale: Double, val peak: Int, val score: Double, val rival: Double, val agreeing: Int, val weakest: Double)

    /**
     * Null unless one clear shift shows up across most of what was heard. Measured against speech this
     * is good to about a third of a second, so anything closer is left alone.
     */
    fun alignToSpeech(downloaded: List<Cue>, windows: List<SpeechWindow>): Correction? {
        if (windows.size < 4 || downloaded.size < 20) return null
        var best = fit(downloaded, windows, 1.0)
        val plain = best.score
        for (scale in rateFixes.take(4)) {
            val other = fit(downloaded, windows, scale)
            if (other.score >= plain + 0.06 && other.score > best.score) best = other
        }
        if (best.score < 0.3 || best.score - best.rival < 0.12 || best.weakest < 0.2 ||
            best.agreeing < windows.size * 0.6 || best.peak <= 20 || best.peak >= 2 * REACH - 20
        ) {
            return null
        }
        val delay = (best.peak - REACH) / RATE
        return if (best.scale == 1.0 && abs(delay) < 0.4) IDENTITY else Correction(delay, best.scale)
    }

    private fun fit(cues: List<Cue>, windows: List<SpeechWindow>, scale: Double): Fit {
        val curves = windows.map { curve(cues, it, scale) }
        val total = DoubleArray(2 * REACH + 1) { i -> curves.sumOf { it[i] } / windows.size }
        var peak = 0
        for (i in total.indices) if (total[i] > total[peak]) peak = i
        var rival = 0.0
        for (i in total.indices) if (abs(i - peak) > 30) rival = max(rival, total[i])
        val around = max(0, peak - 4)..min(total.size - 1, peak + 4)
        val nearby = curves.map { curve -> around.maxOf { curve[it] } }
        val weakest = (0..1).minOf { half -> nearby.filterIndexed { i, _ -> i % 2 == half }.average() }
        return Fit(scale, peak, total[peak], rival, nearby.count { it > total[peak] * 0.6 }, weakest)
    }

    /** The correlation between speech and subtitle for every shift in range. */
    private fun curve(cues: List<Cue>, window: SpeechWindow, scale: Double): DoubleArray {
        val n = window.envelope.size
        val width = n + 2 * REACH
        val origin = window.start - REACH / RATE
        val bits = BooleanArray(width)
        for (cue in cues) {
            val a = max(0, ((cue.start * scale - origin) * RATE).roundToInt())
            val b = min(width, ((cue.end * scale - origin) * RATE).roundToInt())
            for (i in a until b) bits[i] = true
        }
        val runs = ArrayList<Int>()
        var i = 0
        while (i < width) {
            if (!bits[i]) {
                i++
                continue
            }
            runs += i
            while (i < width && bits[i]) i++
            runs += i
        }
        val prefix = DoubleArray(n + 1)
        var energy = 0.0
        for (k in 0 until n) {
            prefix[k + 1] = prefix[k] + window.envelope[k]
            energy += window.envelope[k] * window.envelope[k]
        }
        val scores = DoubleArray(2 * REACH + 1)
        if (energy <= 0 || runs.isEmpty()) return scores
        val edges = runs.toIntArray()
        for (lag in scores.indices) {
            val offset = 2 * REACH - lag
            var sum = 0.0
            var covered = 0
            for (r in edges.indices step 2) {
                val from = max(0, edges[r] - offset)
                val to = min(n, edges[r + 1] - offset)
                if (from >= to) continue
                sum += prefix[to] - prefix[from]
                covered += to - from
            }
            val c = covered.toDouble()
            scores[lag] = sum / sqrt(max(c * (n - c) / n, n * 0.05) * energy)
        }
        return scores
    }

    private fun median(values: List<Double>): Double = values.sorted()[values.size / 2]

    // Reading and rewriting. These work on bytes, so every other byte stays as it was in any encoding.

    private class Clock(val from: Int, val to: Int, val seconds: Double, val comma: Boolean)

    private class Timing(val start: Clock, val end: Clock, val text: Int) {
        val ass get() = text >= 0
    }

    private inline fun forEachLine(bytes: ByteArray, visit: (Int, Int) -> Unit) {
        var start = 0
        while (start < bytes.size) {
            var end = start
            while (end < bytes.size && bytes[end].toInt() != 10) end++
            visit(start, end)
            start = end + 1
        }
    }

    /** Lines worth aligning on, earliest first. */
    fun cues(data: ByteArray): List<Cue> {
        val bytes = asciiCompatible(data)
        val cues = ArrayList<Cue>()
        var current: Timing? = null
        val body = StringBuilder()
        fun finish() {
            current?.let { add(it, body.toString(), cues) }
            current = null
            body.setLength(0)
        }
        forEachLine(bytes) { from, to ->
            val timing = dialogue(bytes, from, to) ?: arrow(bytes, from, to)
            when {
                timing?.ass == true -> add(timing, String(bytes, timing.text, to - timing.text, Charsets.UTF_8), cues)
                timing != null -> {
                    finish()
                    current = timing
                }
                current == null -> Unit
                (from until to).all { isSpace(bytes[it]) } -> finish()
                else -> body.append(' ').append(String(bytes, from, to - from, Charsets.UTF_8))
            }
        }
        finish()
        return cues.sortedBy { it.start }
    }

    /** The same file with only its times changed. */
    fun rewrite(data: ByteArray, correction: Correction): ByteArray {
        if (correction.isIdentity) return data
        val bytes = asciiCompatible(data)
        val output = ByteArrayOutputStream(bytes.size + 1024)
        var cursor = 0
        forEachLine(bytes) { from, to ->
            val timing = dialogue(bytes, from, to) ?: arrow(bytes, from, to)
            if (timing != null) {
                for (clock in listOf(timing.start, timing.end)) {
                    output.write(bytes, cursor, clock.from - cursor)
                    output.write(format(correction.apply(clock.seconds), clock.comma, timing.ass).toByteArray())
                    cursor = clock.to
                }
            }
        }
        output.write(bytes, cursor, bytes.size - cursor)
        return output.toByteArray()
    }

    private fun asciiCompatible(data: ByteArray): ByteArray {
        if (data.size < 2) return data
        val head = (data[0].toInt() and 0xFF) * 256 + (data[1].toInt() and 0xFF)
        return if (head == 0xFFFE || head == 0xFEFF) String(data, Charsets.UTF_16).toByteArray() else data
    }

    private fun add(timing: Timing, text: String, cues: MutableList<Cue>) {
        val start = timing.start.seconds
        val end = timing.end.seconds
        if (end <= start || end - start > 20 || start >= 86400) return
        if ('♪' in text || '♫' in text) return
        val raw = text.replace("\\N", " ").replace("\\n", " ").replace("\\h", " ").lowercase(Locale.ROOT)
        val clean = StringBuilder()
        var closing: Char? = null
        var gap = false
        var i = 0
        while (i < raw.length) {
            val point = raw.codePointAt(i)
            i += Character.charCount(point)
            when {
                closing != null -> if (point == closing.code) closing = null
                point == '<'.code -> { closing = '>'; gap = true }
                point == '{'.code -> { closing = '}'; gap = true }
                point == '['.code -> { closing = ']'; gap = true }
                point == '('.code -> { closing = ')'; gap = true }
                isWordPart(point) -> {
                    if (gap && clean.isNotEmpty()) clean.append(' ')
                    gap = false
                    clean.appendCodePoint(point)
                }
                else -> gap = true
            }
        }
        if (clean.isNotEmpty()) cues += Cue(start, end, clean.toString())
    }

    private fun isWordPart(point: Int): Boolean {
        val type = Character.getType(point)
        return Character.isLetterOrDigit(point) ||
            type == Character.NON_SPACING_MARK.toInt() || type == Character.COMBINING_SPACING_MARK.toInt()
    }

    private fun isSpace(byte: Byte) = byte.toInt().let { it == 32 || it == 9 || it == 13 }

    private fun isDigit(byte: Byte) = byte.toInt() in 48..57

    private fun skipSpaces(bytes: ByteArray, from: Int, to: Int): Int {
        var i = from
        while (i < to && isSpace(bytes[i])) i++
        return i
    }

    private fun arrow(bytes: ByteArray, from: Int, to: Int): Timing? {
        // A timing line opens with a digit.
        var i = skipSpaces(bytes, from, to)
        if (i >= to || !isDigit(bytes[i])) return null
        val start = clock(bytes, i, to) ?: return null
        i = skipSpaces(bytes, start.to, to)
        if (i + 3 > to || bytes[i].toInt() != 45 || bytes[i + 1].toInt() != 45 || bytes[i + 2].toInt() != 62) return null
        val end = clock(bytes, skipSpaces(bytes, i + 3, to), to) ?: return null
        return Timing(start, end, -1)
    }

    private val dialoguePrefix = "Dialogue:".toByteArray()

    private fun dialogue(bytes: ByteArray, from: Int, to: Int): Timing? {
        if (to - from <= dialoguePrefix.size || dialoguePrefix.indices.any { bytes[from + it] != dialoguePrefix[it] }) return null
        // Layer, start, end, style and so on; the text follows the ninth comma.
        val commas = (from until to).asSequence().filter { bytes[it].toInt() == 44 }.take(9).toList()
        if (commas.size < 9) return null
        fun field(n: Int) = clock(bytes, skipSpaces(bytes, commas[n] + 1, commas[n + 1]), commas[n + 1])
        return Timing(field(0) ?: return null, field(1) ?: return null, commas[8] + 1)
    }

    private fun clock(bytes: ByteArray, start: Int, limit: Int): Clock? {
        var i = start
        var total = 0
        var parts = 0
        while (true) {
            val from = i
            var value = 0
            while (i < limit && i - from < 4 && isDigit(bytes[i])) value = value * 10 + (bytes[i++] - 48)
            if (i == from) return null
            total = total * 60 + value
            parts++
            if (i < limit && bytes[i].toInt() == 58 && parts < 3) i++ else break
        }
        if (parts < 2 || i + 1 >= limit || (bytes[i].toInt() != 44 && bytes[i].toInt() != 46)) return null
        val comma = bytes[i++].toInt() == 44
        val from = i
        var fraction = 0.0
        var place = 0.1
        while (i < limit && i - from < 3 && isDigit(bytes[i])) {
            fraction += (bytes[i++] - 48) * place
            place /= 10
        }
        return if (i > from) Clock(start, i, total + fraction, comma) else null
    }

    private fun format(time: Double, comma: Boolean, ass: Boolean): String {
        val units = if (ass) 100 else 1000
        val total = Math.round(max(0.0, time) * units)
        val whole = total / units
        fun pad(value: Long, width: Int) = value.toString().padStart(width, '0')
        val mark = if (comma && !ass) "," else "."
        return "${pad(whole / 3600, if (ass) 1 else 2)}:${pad(whole / 60 % 60, 2)}:${pad(whole % 60, 2)}" +
            mark + pad(total % units, if (ass) 2 else 3)
    }
}
