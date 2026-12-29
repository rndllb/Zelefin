import XCTest
@testable import Zelefin

final class SubtitleTimingTests: XCTestCase {
    private let pal = 25025.0 / 24000

    func testAConstantLeadIsMeasuredFromMatchingLines() throws {
        let lines = script(seed: 1)
        let fix = try XCTUnwrap(SubtitleTiming.align(downloaded: undo(lines, delay: 1.02), reference: lines))
        XCTAssertEqual(fix.scale, 1)
        XCTAssertEqual(fix.delay, 1.02, accuracy: 0.01)
        XCTAssertEqual(SubtitleTiming.align(downloaded: lines, reference: lines), .identity)
    }

    func testAFrameRateMismatchOverAFullHourIsFixed() throws {
        let lines = script(seed: 1)
        let fix = try XCTUnwrap(SubtitleTiming.align(downloaded: undo(lines, delay: -5, scale: pal), reference: lines))
        XCTAssertEqual(fix.scale, pal, accuracy: 0.0001)
        XCTAssertEqual(fix.delay, -5, accuracy: 0.05)
    }

    func testAnotherLanguageIsMatchedByRhythm() throws {
        let lines = script(seed: 1)
        let other = undo(lines, delay: 7, scale: 1 / pal).enumerated()
            .filter { $0.offset % 6 != 0 }
            .map { SubtitleTiming.Cue(start: $0.element.start, end: $0.element.end, text: "autre ligne \($0.offset)") }
        let fix = try XCTUnwrap(SubtitleTiming.align(downloaded: other, reference: lines))
        XCTAssertEqual(fix.scale, 1 / pal, accuracy: 0.0002)
        XCTAssertEqual(fix.delay, 7, accuracy: 0.15)
    }

    func testAnUnrelatedSubtitleIsLeftAlone() {
        let lines = script(seed: 1)
        let other = script(seed: 2)
        XCTAssertNil(SubtitleTiming.align(downloaded: other, reference: lines))
        XCTAssertNil(SubtitleTiming.align(downloaded: other, speech: windows(lines)))
        // A stray line far past the rest must not trip anything up.
        let stray = other + [SubtitleTiming.Cue(start: 90_000, end: 90_001, text: "")]
        XCTAssertNil(SubtitleTiming.align(downloaded: stray, reference: lines))
    }

    func testSpeechRecoversAShiftAndAFrameRate() throws {
        let lines = script(seed: 1)
        let heard = windows(lines)
        let shift = try XCTUnwrap(SubtitleTiming.align(downloaded: undo(lines, delay: 1.5), speech: heard))
        XCTAssertEqual(shift.delay, 1.5, accuracy: 0.15)
        XCTAssertEqual(shift.scale, 1)
        let drift = try XCTUnwrap(SubtitleTiming.align(downloaded: undo(lines, delay: -3, scale: pal), speech: heard))
        XCTAssertEqual(drift.scale, pal, accuracy: 0.0001)
        XCTAssertEqual(drift.delay, -3, accuracy: 0.15)
    }

    func testSyllablesStandOutFromASteadyTone() {
        // A steady tone throughout, with a pulsing one from 10 to 20 seconds.
        let samples = (0..<SubtitleTiming.sampleRate * 30).map { i -> Int16 in
            let t = Double(i) / Double(SubtitleTiming.sampleRate)
            let pulse = (10..<20).contains(t) ? 8000 * max(0, sin(2 * .pi * 4 * t)) * sin(2 * .pi * 1100 * t) : 0
            return Int16(2000 * sin(2 * .pi * 700 * t) + pulse)
        }
        let envelope = SubtitleTiming.envelope(samples)
        XCTAssertEqual(envelope.count, 600)
        XCTAssertGreaterThan(envelope[220..<380].reduce(0, +), 80)
        XCTAssertLessThan(envelope[20..<180].reduce(0, +), 0)
    }

    func testRewriteMovesOnlyTimesAndKeepsTheEncoding() {
        // Latin-1 "é", and a time inside the dialogue that has to stay.
        var source = Data("1\r\n00:00:58,900 --> 00:01:02,000\r\nCaf".utf8)
        source.append(0xE9)
        source.append(Data(" at 12:30.50\r\n\r\n".utf8))
        var wanted = Data("1\r\n00:01:00,000 --> 00:01:03,100\r\nCaf".utf8)
        wanted.append(0xE9)
        wanted.append(Data(" at 12:30.50\r\n\r\n".utf8))
        XCTAssertEqual(SubtitleTiming.rewrite(source, correction: .init(delay: 1.1, scale: 1)), wanted)
    }

    func testVTTAndASSRoundTrip() {
        let vtt = Data("WEBVTT\n\n01:02.000 --> 01:04.000 align:start\nHello there\n".utf8)
        let movedVTT = SubtitleTiming.rewrite(vtt, correction: .init(delay: 2, scale: 1))
        XCTAssertEqual(SubtitleTiming.cues(in: movedVTT), [.init(start: 64, end: 66, text: "hello there")])
        let ass = Data("[Events]\nDialogue: 0,0:00:59.50,0:01:01.00,Default,,0,0,0,,{\\i1}Hello,\\Nthere\n".utf8)
        let movedASS = SubtitleTiming.rewrite(ass, correction: .init(delay: 0.5, scale: 1))
        XCTAssertTrue(String(decoding: movedASS, as: UTF8.self).contains("Dialogue: 0,0:01:00.00,0:01:01.50,Default"))
        XCTAssertEqual(SubtitleTiming.cues(in: movedASS), [.init(start: 60, end: 61.5, text: "hello there")])
    }

    // MARK: Fixtures

    /// An hour of irregular dialogue.
    private func script(seed: UInt64) -> [SubtitleTiming.Cue] {
        var state = seed &* 0x9E37_79B9_7F4A_7C15
        func random() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 40) / Double(1 << 24)
        }
        var cues: [SubtitleTiming.Cue] = []
        var time = 120.0
        while time < 3600 {
            let length = 1 + random() * 3
            cues.append(.init(start: time, end: time + length, text: "script \(seed) line \(cues.count)"))
            time += length + 0.2 + random() * random() * 14
        }
        return cues
    }

    /// The lines that `delay` and `scale` put back in place.
    private func undo(_ cues: [SubtitleTiming.Cue], delay: Double, scale: Double = 1) -> [SubtitleTiming.Cue] {
        cues.map { .init(start: ($0.start - delay) / scale, end: ($0.end - delay) / scale, text: $0.text) }
    }

    private func windows(_ cues: [SubtitleTiming.Cue]) -> [SubtitleTiming.SpeechWindow] {
        SubtitleTiming.listeningStarts(for: cues).map { start in
            let near = cues.filter { $0.end > start && $0.start < start + 30 }
            let raw = (0..<600).map { i -> Double in
                let t = start + Double(i) / 20
                return near.contains { $0.start <= t && t < $0.end } ? 1 : 0
            }
            let mean = raw.reduce(0, +) / 600
            return .init(start: start, envelope: raw.map { $0 - mean })
        }
    }
}
