#if os(tvOS)
import AVKit
import CoreMedia
import UIKit

/// Asks the Apple TV to switch to the video's frame rate and dynamic range while the MPV player is on
/// screen. tvOS only does so when Match Content is on in its own settings; AVKit playback asks by itself.
@MainActor
enum DisplayMatching {
    static func apply(for mpv: MPVPlayback) async {
        let values = await mpv.values(of: [
            "container-fps", "video-params/gamma", "video-params/primaries", "video-params/w", "video-params/h"
        ])
        guard let manager = displayManager, manager.isDisplayCriteriaMatchingEnabled,
              let rate = values["container-fps"].flatMap(Float.init), rate > 0,
              let width = values["video-params/w"].flatMap(Int32.init),
              let height = values["video-params/h"].flatMap(Int32.init),
              let format = formatDescription(
                width: width, height: height,
                gamma: values["video-params/gamma"], primaries: values["video-params/primaries"]
              ) else { return }
        manager.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: rate, formatDescription: format)
    }

    static func reset() {
        displayManager?.preferredDisplayCriteria = nil
    }

    private static var displayManager: AVDisplayManager? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .avDisplayManager
    }

    private static func formatDescription(
        width: Int32, height: Int32, gamma: String?, primaries: String?
    ) -> CMVideoFormatDescription? {
        let wide = primaries == "bt.2020"
        let transfer = switch gamma {
        case "pq": kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ
        case "hlg": kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG
        default: kCMFormatDescriptionTransferFunction_ITU_R_709_2
        }
        let extensions: [CFString: Any] = [
            kCMFormatDescriptionExtension_ColorPrimaries: wide
                ? kCMFormatDescriptionColorPrimaries_ITU_R_2020 : kCMFormatDescriptionColorPrimaries_ITU_R_709_2,
            kCMFormatDescriptionExtension_TransferFunction: transfer,
            kCMFormatDescriptionExtension_YCbCrMatrix: wide
                ? kCMFormatDescriptionYCbCrMatrix_ITU_R_2020 : kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2
        ]
        var description: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            codecType: kCMVideoCodecType_HEVC,
            width: width,
            height: height,
            extensions: extensions as CFDictionary,
            formatDescriptionOut: &description
        )
        return description
    }
}
#endif
