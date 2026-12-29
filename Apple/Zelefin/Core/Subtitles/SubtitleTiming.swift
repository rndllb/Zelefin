import Foundation

/// Lines a saved subtitle up with the title it is played against. `SubtitleTiming.kt` on Android does
/// the same sums, so keep the two in step.
enum SubtitleTiming {
    struct Cue: Equatable, Sendable {
        var start: Double
        var end: Double
        /// Lowercased letters and digits only, without tags or sound descriptions.
        var text: String
    }

    struct Correction: Codable, Equatable, Sendable {
        /// Added after scaling. Positive moves the subtitle later.
        var delay: Double
        /// 1 when the subtitle only needs a constant shift.
        var scale: Double

        static let identity = Correction(delay: 0, scale: 1)

        var isIdentity: Bool { delay == 0 && scale == 1 }

        func apply(_ time: Double) -> Double { max(0, delay + scale * time) }
    }

    /// How much speech there seems to be in one stretch of the audio, `rate` values a second.
    struct SpeechWindow: Sendable {
        var start: Double
        var envelope: [Double]
    }

    static let sampleRate = 8000
    static let windowLength = 30.0
    private static let rate = 20.0

    /// Subtitles are often timed for a PAL or film release of the same title.
    private static let rateFixes: [Double] = [
        25_025.0 / 24_000.0, 24_000.0 / 25_025.0, 25.0 / 24.0, 24.0 / 25.0, 1.001, 1.0 / 1.001,
    ]

    // MARK: Against another subtitle

    /// Nil when the two files do not agree closely enough to move anything. A file that is already
    /// in time gets `.identity`.
    static func align(downloaded: [Cue], reference: [Cue]) -> Correction? {
        guard downloaded.count >= 12, reference.count >= 12 else { return nil }
        let found = fromWords(downloaded, reference) ?? fromPattern(downloaded, reference)
        guard let found else { return nil }
        return found.scale == 1 && abs(found.delay) < 0.1 ? .identity : found
    }

    private struct Anchor {
        var x: Double
        var y: Double
    }

    /// Lines that appear word for word once in each file.
    private static func fromWords(_ downloaded: [Cue], _ reference: [Cue]) -> Correction? {
        func unique(_ cues: [Cue]) -> [String: Double] {
            var seen: [String: Double] = [:]
            var repeated = Set<String>()
            for cue in cues where cue.text.count >= 10 {
                if seen[cue.text] != nil { repeated.insert(cue.text) }
                seen[cue.text] = cue.start
            }
            for key in repeated { seen[key] = nil }
            return seen
        }
        let theirs = unique(reference)
        let mine = unique(downloaded)
        let anchors = mine.compactMap { key, x in theirs[key].map { Anchor(x: x, y: $0) } }.sorted { $0.x < $1.x }
        guard anchors.count >= 8 else { return nil }

        func support(_ fit: Correction, within tolerance: Double) -> Int {
            anchors.reduce(0) { $0 + (abs($1.y - (fit.delay + fit.scale * $1.x)) <= tolerance ? 1 : 0) }
        }
        // Try the shift of a spread of lines, and the drift between pairs of them.
        let picks = (0..<min(20, anchors.count)).map { anchors[$0 * anchors.count / min(20, anchors.count)] }
        var best = Correction.identity
        var bestSupport = 0
        func consider(_ fit: Correction) {
            let count = support(fit, within: 0.6)
            if count > bestSupport { best = fit; bestSupport = count }
        }
        for pick in picks { consider(Correction(delay: pick.y - pick.x, scale: 1)) }
        if bestSupport < anchors.count * 9 / 10 {
            for (i, a) in picks.enumerated() {
                for b in picks[(i + 1)...] where b.x - a.x > 60 {
                    let scale = (b.y - a.y) / (b.x - a.x)
                    guard (0.94...1.06).contains(scale) else { continue }
                    consider(Correction(delay: a.y - scale * a.x, scale: scale))
                }
            }
        }
        guard bestSupport >= 8 else { return nil }

        var fit = best
        var inliers: [Anchor] = []
        for tolerance in [1.0, 0.5, 0.5] {
            inliers = anchors.filter { abs($0.y - (fit.delay + fit.scale * $0.x)) <= tolerance }
            guard inliers.count >= 8 else { return nil }
            fit = leastSquares(inliers)
        }
        guard inliers.count * 10 >= anchors.count * 6, (0.94...1.06).contains(fit.scale), abs(fit.delay) <= 120,
              let first = inliers.first, let last = inliers.last else { return nil }
        if abs(fit.scale - 1) * (last.x - first.x) < 0.25 {
            fit = Correction(delay: median(inliers.map { $0.y - $0.x }), scale: 1)
        }
        return fit
    }

    private static func leastSquares(_ anchors: [Anchor]) -> Correction {
        let n = Double(anchors.count)
        let mx = anchors.reduce(0) { $0 + $1.x } / n
        let my = anchors.reduce(0) { $0 + $1.y } / n
        var xx = 0.0, xy = 0.0
        for a in anchors {
            xx += (a.x - mx) * (a.x - mx)
            xy += (a.x - mx) * (a.y - my)
        }
        let scale = xx > 1 ? xy / xx : 1
        return Correction(delay: my - scale * mx, scale: scale)
    }

    /// For another language or wording: when lines start follows the same rhythm.
    private static func fromPattern(_ downloaded: [Cue], _ reference: [Cue]) -> Correction? {
        let reach = 600 // tenths of a second either way
        let starts = reference.map(\.start)
        var best: (fit: Correction, votes: Int, rival: Int)?
        for scale in [1.0] + rateFixes {
            var votes = [Int](repeating: 0, count: 2 * reach + 10)
            var low = 0
            for cue in downloaded {
                let t = cue.start * scale
                while low < starts.count, starts[low] < t - 60 { low += 1 }
                var i = low
                while i < starts.count, starts[i] <= t + 60 {
                    let bin = Int(((starts[i] - t) * 10).rounded(.down)) + reach
                    votes[bin] += 1
                    i += 1
                }
            }
            // Count half a second around each bin.
            var sums = [Int](repeating: 0, count: 2 * reach + 1)
            var running = votes[0] + votes[1]
            for bin in 0...2 * reach {
                running += votes[bin + 2]
                if bin >= 3 { running -= votes[bin - 3] }
                sums[bin] = running
            }
            var peak = 0
            for bin in sums.indices where sums[bin] > sums[peak] { peak = bin }
            var rival = 0
            for bin in sums.indices where abs(bin - peak) > 20 { rival = max(rival, sums[bin]) }
            let fit = Correction(delay: Double(peak - reach) / 10 + 0.05, scale: scale)
            if best == nil || Double(sums[peak]) > Double(best!.votes) * 1.1 {
                best = (fit, sums[peak], rival)
            }
        }
        guard let best, best.votes >= 15, Double(best.votes) >= Double(best.rival) * 1.5 else { return nil }

        // Settle on the exact shift, and the exact drift.
        var fit = best.fit
        for pass in 0..<3 {
            var near: [Anchor] = []
            var low = 0
            for cue in downloaded {
                let t = fit.delay + fit.scale * cue.start
                while low < starts.count, starts[low] < t - 0.4 { low += 1 }
                var i = low
                var closest: Double?
                while i < starts.count, starts[i] <= t + 0.4 {
                    if closest == nil || abs(starts[i] - t) < abs(closest! - t) { closest = starts[i] }
                    i += 1
                }
                if let closest { near.append(Anchor(x: cue.start, y: closest)) }
            }
            guard near.count >= 12 else { return nil }
            let flat = Correction(delay: fit.delay + median(near.map { $0.y - (fit.delay + fit.scale * $0.x) }), scale: fit.scale)
            let free = leastSquares(near)
            let drift = abs(free.scale - fit.scale) * (near[near.count - 1].x - near[0].x)
            fit = pass > 0 && drift > 0.25 && abs(free.scale - best.fit.scale) < 0.003 ? free : flat
        }
        guard correlation(downloaded, reference, fit) >= 0.4 else { return nil }
        return fit
    }

    /// How well the times something is on screen overlap, from -1 to 1.
    private static func correlation(_ downloaded: [Cue], _ reference: [Cue], _ fit: Correction) -> Double {
        let start = max(reference[0].start, fit.apply(downloaded[0].start))
        let end = min(reference[reference.count - 1].end, fit.apply(downloaded[downloaded.count - 1].end))
        guard end - start > 30 else { return 0 }
        let count = Int((end - start) * 10)
        func bits(_ cues: [Cue], _ fit: Correction) -> [Bool] {
            var bits = [Bool](repeating: false, count: count)
            for cue in cues {
                let a = max(0, Int((fit.apply(cue.start) - start) * 10))
                let b = min(count, Int((fit.apply(cue.end) - start) * 10))
                if a < b { for i in a..<b { bits[i] = true } }
            }
            return bits
        }
        let left = bits(reference, .identity), right = bits(downloaded, fit)
        var a = 0.0, b = 0.0, both = 0.0
        for i in 0..<count {
            if left[i] { a += 1 }
            if right[i] { b += 1; if left[i] { both += 1 } }
        }
        let n = Double(count)
        let spread = (a * (n - a) * b * (n - b)).squareRoot()
        return spread > 0 ? (both * n - a * b) / spread : 0
    }

    // MARK: Against the audio

    /// Where to listen: one good stretch of dialogue in each part of the subtitle.
    static func listeningStarts(for cues: [Cue]) -> [Double] {
        guard let first = cues.first?.start, let last = cues.last?.end else { return [] }
        let span = last - first
        guard span >= 4 * windowLength else { return [] }
        let count = span >= 8 * 45 ? 8 : max(4, Int(span / 45))
        let part = span / Double(count)
        var starts: [Double] = []
        var index = 0
        for number in 0..<count {
            let from = first + part * Double(number)
            let to = from + part
            while index < cues.count, cues[index].start < from { index += 1 }
            var bestStart = from, bestScore = -Double.infinity
            var start = from
            while start + windowLength <= to + 0.001 || start == from {
                var spoken = 0.0, lines = 0.0
                var i = index
                while i < cues.count, cues[i].start < start + windowLength {
                    if cues[i].start >= start {
                        spoken += min(cues[i].end, start + windowLength) - cues[i].start
                        lines += 1
                    }
                    i += 1
                }
                // Several lines with quiet between them say the most.
                let score = min(lines, 6) - abs(spoken / windowLength - 0.55) * 20
                if score > bestScore { bestScore = score; bestStart = start }
                start += 10
            }
            starts.append(bestStart.rounded())
        }
        return starts
    }

    /// Speech pulses at the pace of syllables, while music and effects mostly hold a level.
    static func envelope(_ samples: [Int16]) -> [Double] {
        let step = sampleRate / Int(rate)
        let count = samples.count / step
        guard count > 20 else { return [] }
        var high1 = Biquad(highPass: true, cutoff: 350)
        var high2 = Biquad(highPass: true, cutoff: 350)
        var low = Biquad(highPass: false, cutoff: 2500)
        var level = [Double](repeating: 0, count: count)
        for frame in 0..<count {
            var sum = 0.0
            for i in frame * step..<(frame + 1) * step {
                let v = low.run(high2.run(high1.run(Double(samples[i]) / 32768)))
                sum += v * v
            }
            level[frame] = (sum / Double(step)).squareRoot()
        }
        let floor = level.reduce(0, +) / Double(count) * 0.05 + 0.0001
        let loudness = level.map { log($0 + floor) }
        var pulse = [Double](repeating: 0, count: count)
        for i in 1..<count { pulse[i] = min(1.5, abs(loudness[i] - loudness[i - 1])) }
        let a = normalized(smoothed(pulse, 10)), b = normalized(smoothed(loudness, 5))
        return normalized((0..<count).map { a[$0] + 0.5 * b[$0] })
    }

    private struct Biquad {
        let b0, b1, b2, a1, a2: Double
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

        init(highPass: Bool, cutoff: Double) {
            let w = 2 * Double.pi * cutoff / Double(SubtitleTiming.sampleRate)
            let c = cos(w), alpha = sin(w) / (2 * 0.7071), a0 = 1 + alpha
            let edge = highPass ? (1 + c) / 2 : (1 - c) / 2
            b0 = edge / a0
            b1 = (highPass ? -(1 + c) : 1 - c) / a0
            b2 = edge / a0
            a1 = -2 * c / a0
            a2 = (1 - alpha) / a0
        }

        mutating func run(_ x: Double) -> Double {
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }

    private static func smoothed(_ values: [Double], _ width: Int) -> [Double] {
        values.indices.map { i in
            let from = max(0, i - width / 2), to = min(values.count, i - width / 2 + width)
            var sum = 0.0
            for j in from..<to { sum += values[j] }
            return sum / Double(to - from)
        }
    }

    private static func normalized(_ values: [Double]) -> [Double] {
        let n = Double(values.count)
        let mean = values.reduce(0, +) / n
        let spread = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / n).squareRoot()
        guard spread > 1e-9 else { return values.map { _ in 0 } }
        let clipped = values.map { min(2, max(-2, ($0 - mean) / spread)) }
        let again = clipped.reduce(0, +) / n
        return clipped.map { $0 - again }
    }

    private struct Fit {
        var scale: Double
        var peak: Int
        var score: Double
        var rival: Double
        var agreeing: Int
        /// The weaker of two interleaved halves, so one lucky stretch can't carry the rest.
        var weakest: Double
    }

    private static let reach = 600 // frames either way: 30 seconds

    /// Nil unless one clear shift shows up across most of what was heard. Measured against speech this
    /// is good to about a third of a second, so anything closer is left alone.
    static func align(downloaded: [Cue], speech windows: [SpeechWindow]) -> Correction? {
        guard windows.count >= 4, downloaded.count >= 20 else { return nil }
        var best = fit(downloaded, windows, scale: 1)
        let plain = best.score
        for scale in rateFixes.prefix(4) {
            let other = fit(downloaded, windows, scale: scale)
            if other.score >= plain + 0.06, other.score > best.score { best = other }
        }
        guard best.score >= 0.3, best.score - best.rival >= 0.12, best.weakest >= 0.2,
              Double(best.agreeing) >= Double(windows.count) * 0.6,
              best.peak > 20, best.peak < 2 * reach - 20 else { return nil }
        let delay = Double(best.peak - reach) / rate
        return best.scale == 1 && abs(delay) < 0.4 ? .identity : Correction(delay: delay, scale: best.scale)
    }

    private static func fit(_ cues: [Cue], _ windows: [SpeechWindow], scale: Double) -> Fit {
        let lags = 2 * reach + 1
        var total = [Double](repeating: 0, count: lags)
        let curves = windows.map { curve(cues, $0, scale: scale) }
        for curve in curves {
            for i in 0..<lags { total[i] += curve[i] / Double(windows.count) }
        }
        var peak = 0
        for i in 0..<lags where total[i] > total[peak] { peak = i }
        var rival = 0.0
        for i in 0..<lags where abs(i - peak) > 30 { rival = max(rival, total[i]) }
        let nearby = curves.map { $0[max(0, peak - 4)...min(lags - 1, peak + 4)].max() ?? 0 }
        let halves = (0..<2).map { half in
            let values = nearby.indices.filter { $0 % 2 == half }.map { nearby[$0] }
            return values.reduce(0, +) / Double(values.count)
        }
        return Fit(scale: scale, peak: peak, score: total[peak], rival: rival,
                   agreeing: nearby.filter { $0 > total[peak] * 0.6 }.count, weakest: halves.min() ?? 0)
    }

    /// The correlation between speech and subtitle for every shift in range.
    private static func curve(_ cues: [Cue], _ window: SpeechWindow, scale: Double) -> [Double] {
        let n = window.envelope.count
        let width = n + 2 * reach
        let origin = window.start - Double(reach) / rate
        var bits = [Bool](repeating: false, count: width)
        for cue in cues {
            let a = max(0, Int(((cue.start * scale - origin) * rate).rounded()))
            let b = min(width, Int(((cue.end * scale - origin) * rate).rounded()))
            if a < b { for i in a..<b { bits[i] = true } }
        }
        var runs: [(Int, Int)] = []
        var i = 0
        while i < width {
            guard bits[i] else { i += 1; continue }
            let from = i
            while i < width, bits[i] { i += 1 }
            runs.append((from, i))
        }
        var prefix = [Double](repeating: 0, count: n + 1)
        var energy = 0.0
        for i in 0..<n {
            prefix[i + 1] = prefix[i] + window.envelope[i]
            energy += window.envelope[i] * window.envelope[i]
        }
        var scores = [Double](repeating: 0, count: 2 * reach + 1)
        guard energy > 0, !runs.isEmpty else { return scores }
        let length = Double(n)
        for lag in 0...2 * reach {
            let offset = 2 * reach - lag
            var sum = 0.0, covered = 0
            for (a, b) in runs {
                let from = max(0, a - offset), to = min(n, b - offset)
                guard from < to else { continue }
                sum += prefix[to] - prefix[from]
                covered += to - from
            }
            let c = Double(covered)
            scores[lag] = sum / (max(c * (length - c) / length, length * 0.05) * energy).squareRoot()
        }
        return scores
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    // MARK: Reading and rewriting

    /// Lines worth aligning on, earliest first.
    static func cues(in data: Data) -> [Cue] {
        let bytes = asciiCompatible(data)
        var cues: [Cue] = []
        var current: (start: Double, end: Double)?
        var body: [UInt8] = []
        func finish() {
            if let current { add(current.start, current.end, body, to: &cues) }
            current = nil
            body = []
        }
        forEachLine(bytes) { line in
            if let ass = dialogue(bytes, line) {
                add(ass.start.seconds, ass.end.seconds, Array(bytes[ass.text..<line.upperBound]), to: &cues)
            } else if let timing = arrow(bytes, line) {
                finish()
                current = (timing.start.seconds, timing.end.seconds)
            } else if current != nil {
                if bytes[line].allSatisfy(isSpace) {
                    finish()
                } else {
                    body.append(32)
                    body.append(contentsOf: bytes[line])
                }
            }
        }
        finish()
        return cues.sorted { $0.start < $1.start }
    }

    /// The same file with only its times changed. Every other byte stays as it was, whatever the encoding.
    static func rewrite(_ data: Data, correction: Correction) -> Data {
        guard !correction.isIdentity else { return data }
        let bytes = asciiCompatible(data)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count + 1024)
        var cursor = 0
        func replace(_ clock: Clock, ass: Bool) {
            output.append(contentsOf: bytes[cursor..<clock.range.lowerBound])
            output.append(contentsOf: Array(format(correction.apply(clock.seconds), comma: clock.comma, ass: ass).utf8))
            cursor = clock.range.upperBound
        }
        forEachLine(bytes) { line in
            if let ass = dialogue(bytes, line) {
                replace(ass.start, ass: true)
                replace(ass.end, ass: true)
            } else if let timing = arrow(bytes, line) {
                replace(timing.start, ass: false)
                replace(timing.end, ass: false)
            }
        }
        output.append(contentsOf: bytes[cursor...])
        return Data(output)
    }

    private static func asciiCompatible(_ data: Data) -> [UInt8] {
        let bytes = [UInt8](data)
        if bytes.count >= 2, (bytes[0] == 0xFF && bytes[1] == 0xFE) || (bytes[0] == 0xFE && bytes[1] == 0xFF),
           let text = String(data: data, encoding: .utf16) {
            return Array(text.utf8)
        }
        return bytes
    }

    private static func add(_ start: Double, _ end: Double, _ body: [UInt8], to cues: inout [Cue]) {
        guard end > start, end - start <= 20, start < 86400 else { return }
        var raw = String(decoding: body, as: UTF8.self)
        guard !raw.contains("♪"), !raw.contains("♫") else { return }
        raw = raw.replacingOccurrences(of: "\\N", with: " ").replacingOccurrences(of: "\\n", with: " ")
            .replacingOccurrences(of: "\\h", with: " ")
        var text = String.UnicodeScalarView()
        var closing: Unicode.Scalar?
        var gap = false
        for scalar in raw.lowercased().unicodeScalars {
            if let close = closing {
                if scalar == close { closing = nil }
                continue
            }
            switch scalar {
            case "<": closing = ">"; gap = true
            case "{": closing = "}"; gap = true
            case "[": closing = "]"; gap = true
            case "(": closing = ")"; gap = true
            default:
                if isWordPart(scalar) {
                    if gap, !text.isEmpty { text.append(" ") }
                    gap = false
                    text.append(scalar)
                } else {
                    gap = true
                }
            }
        }
        guard !text.isEmpty else { return }
        cues.append(Cue(start: start, end: end, text: String(text)))
    }

    private static func isWordPart(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .decimalNumber: true
        default: false
        }
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 32 || byte == 9 || byte == 13 }

    private static func forEachLine(_ bytes: [UInt8], _ visit: (Range<Int>) -> Void) {
        var start = 0
        while start < bytes.count {
            var end = start
            while end < bytes.count, bytes[end] != 10 { end += 1 }
            visit(start..<end)
            start = end + 1
        }
    }

    private struct Clock {
        var range: Range<Int>
        var seconds: Double
        var comma: Bool
    }

    private static func arrow(_ bytes: [UInt8], _ line: Range<Int>) -> (start: Clock, end: Clock)? {
        var i = line.lowerBound
        while i < line.upperBound, isSpace(bytes[i]) { i += 1 }
        // A timing line opens with a digit.
        guard i < line.upperBound, (48...57).contains(bytes[i]), let start = clock(bytes, at: i, limit: line.upperBound) else { return nil }
        i = start.range.upperBound
        while i < line.upperBound, isSpace(bytes[i]) { i += 1 }
        guard i + 3 <= line.upperBound, bytes[i] == 45, bytes[i + 1] == 45, bytes[i + 2] == 62 else { return nil }
        i += 3
        while i < line.upperBound, isSpace(bytes[i]) { i += 1 }
        guard let end = clock(bytes, at: i, limit: line.upperBound) else { return nil }
        return (start, end)
    }

    private static let dialoguePrefix = Array("Dialogue:".utf8)

    private static func dialogue(_ bytes: [UInt8], _ line: Range<Int>) -> (start: Clock, end: Clock, text: Int)? {
        guard line.count > dialoguePrefix.count, bytes[line].starts(with: dialoguePrefix) else { return nil }
        var commas: [Int] = []
        var i = line.lowerBound
        // Layer, start, end, style and so on; the text follows the ninth comma.
        while i < line.upperBound, commas.count < 9 {
            if bytes[i] == 44 { commas.append(i) }
            i += 1
        }
        guard commas.count == 9 else { return nil }
        func field(_ n: Int) -> Clock? {
            var at = commas[n] + 1
            while at < commas[n + 1], isSpace(bytes[at]) { at += 1 }
            return clock(bytes, at: at, limit: commas[n + 1])
        }
        guard let start = field(0), let end = field(1) else { return nil }
        return (start, end, commas[8] + 1)
    }

    private static func clock(_ bytes: [UInt8], at start: Int, limit: Int) -> Clock? {
        var i = start
        func number() -> Int? {
            let from = i
            var value = 0
            while i < limit, i - from < 4, (48...57).contains(bytes[i]) {
                value = value * 10 + Int(bytes[i] - 48)
                i += 1
            }
            return i > from ? value : nil
        }
        var parts: [Int] = []
        while true {
            guard let value = number() else { return nil }
            parts.append(value)
            if i < limit, bytes[i] == 58, parts.count < 3 { i += 1; continue }
            break
        }
        guard parts.count >= 2, i + 1 < limit, bytes[i] == 44 || bytes[i] == 46 else { return nil }
        let comma = bytes[i] == 44
        i += 1
        var fraction = 0.0, place = 0.1
        let from = i
        while i < limit, i - from < 3, (48...57).contains(bytes[i]) {
            fraction += Double(bytes[i] - 48) * place
            place /= 10
            i += 1
        }
        guard i > from else { return nil }
        let seconds = Double(parts.reduce(0) { $0 * 60 + $1 }) + fraction
        return Clock(range: start..<i, seconds: seconds, comma: comma)
    }

    private static func format(_ time: Double, comma: Bool, ass: Bool) -> String {
        let units = ass ? 100 : 1000
        let total = Int((max(0, time) * Double(units)).rounded())
        let whole = total / units
        func pad(_ value: Int, _ width: Int) -> String {
            let digits = String(value)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        let hours = whole / 3600, minutes = (whole / 60) % 60, seconds = whole % 60
        let head = (ass ? String(hours) : pad(hours, 2)) + ":" + pad(minutes, 2) + ":" + pad(seconds, 2)
        return head + (comma && !ass ? "," : ".") + pad(total % units, ass ? 2 : 3)
    }
}
