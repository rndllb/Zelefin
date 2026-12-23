import Foundation

/// Sound fixes for the MPV player: lining audio up with the picture, and making films easier to hear.
enum AudioAdjustments {
    static let delayKey = "zelefin.audio.delay"
    static let reduceLoudKey = "zelefin.audio.reduce-loud"
    static let boostVoicesKey = "zelefin.audio.boost-voices"
    static let delayStep = 0.05
    static let delayRange: ClosedRange<Double> = -2...2

    static var delay: Double { snapped(UserDefaults.standard.double(forKey: delayKey)) }
    /// Dolby's own dynamic range compression, so it only changes Dolby Digital and Digital Plus audio.
    static var reducesLoudSounds: Bool { UserDefaults.standard.bool(forKey: reduceLoudKey) }
    static var boostsVoices: Bool { UserDefaults.standard.bool(forKey: boostVoicesKey) }

    static func snapped(_ seconds: Double) -> Double {
        let steps = (seconds / delayStep).rounded()
        return min(delayRange.upperBound, max(delayRange.lowerBound, steps * delayStep))
    }

    static func delayTitle(_ seconds: Double) -> String {
        let value = snapped(seconds)
        if value == 0 { return "In sync" }
        return String(format: "%.2f s %@", abs(value), value > 0 ? "later" : "earlier")
    }

    static func mpvProperties(delay: Double, reduceLoud: Bool, boostVoices: Bool) -> [(String, String)] {
        [
            ("audio-delay", String(format: "%.2f", delay)),
            ("ad-lavc-ac3drc", reduceLoud ? "1" : "0"),
            // Lifting speech and lowering rumble sets voices apart without much risk of clipping.
            ("af", boostVoices
                ? "lavfi=[equalizer=f=2500:width_type=o:width=2:g=6,equalizer=f=100:width_type=o:width=2:g=-6]"
                : "")
        ]
    }
}

/// Leaves shows nobody has watched for a while out of Next Up. Jellyfin filters these itself.
enum NextUpCutoff {
    static let key = "zelefin.next-up.recent-only"
    static let days = 90

    static var date: Date? {
        UserDefaults.standard.bool(forKey: key) ? Date(timeIntervalSinceNow: -Double(days) * 86_400) : nil
    }
}
