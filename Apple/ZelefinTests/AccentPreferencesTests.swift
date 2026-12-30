import SwiftUI
import XCTest
@testable import Zelefin

final class AccentPreferencesTests: XCTestCase {
    func testDefaultPresetIsMidnight() {
        XCTAssertEqual(AccentPreferences.defaultId, "midnight")
        XCTAssertEqual(AccentPreferences.midnight.hex, "#4C7DD9")
        XCTAssertEqual(AccentPreferences.hex(from: LoginPalette.periwinkle), AccentPreferences.periwinkle.hex)
        XCTAssertEqual(AccentPreferences.preset(id: "missing").id, "midnight")
        XCTAssertEqual(AccentPreferences.preset(id: "cyan").hex, "#2AD4FC")
    }

    func testSavedPeriwinkleMovesToMidnightOnce() throws {
        let suite = "accent-move-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let perUser = "zelefin.accent.per-user"
        defaults.set("periwinkle", forKey: AccentPreferences.presetIdKey)
        defaults.set(["a": ["preset": "periwinkle", "hex": "#9996D1"], "b": ["preset": "red", "hex": "#4C7DD9"]], forKey: perUser)

        AccentPreferences.moveOldDefaultToMidnight(in: defaults)
        XCTAssertEqual(defaults.string(forKey: AccentPreferences.presetIdKey), "midnight")
        let saved = defaults.dictionary(forKey: perUser) as? [String: [String: String]]
        XCTAssertEqual(saved?["a"]?["preset"], "midnight")
        XCTAssertEqual(saved?["b"]?["preset"], "red")

        defaults.set("periwinkle", forKey: AccentPreferences.presetIdKey)
        AccentPreferences.moveOldDefaultToMidnight(in: defaults)
        XCTAssertEqual(defaults.string(forKey: AccentPreferences.presetIdKey), "periwinkle")
    }

    func testNormalizedHexAcceptsWithAndWithoutHash() {
        XCTAssertEqual(AccentPreferences.normalizedHex("#2ad4fc"), "#2AD4FC")
        XCTAssertEqual(AccentPreferences.normalizedHex("2AD4FC"), "#2AD4FC")
        XCTAssertNil(AccentPreferences.normalizedHex("#FFF"))
        XCTAssertNil(AccentPreferences.normalizedHex("not-a-color"))
    }

    func testColorRoundTripFromHex() {
        let color = AccentPreferences.color(fromHex: "#2AD4FC")
        XCTAssertNotNil(color)
        XCTAssertEqual(AccentPreferences.hex(from: color!), "#2AD4FC")
    }

    func testCustomPresetUsesHex() {
        let preset = AccentPreferences.preset(id: AccentPreferences.customId, customHex: "#FA2D48")
        XCTAssertEqual(preset.id, "custom")
        XCTAssertEqual(preset.hex, "#FA2D48")
        XCTAssertEqual(AccentPreferences.hex(from: preset.color), "#FA2D48")
    }

    func testNamedPresetResolvesById() {
        let red = AccentPreferences.preset(id: "red")
        XCTAssertEqual(red.name, "Red")
        XCTAssertEqual(red.hex, "#FA2D48")
    }
}
