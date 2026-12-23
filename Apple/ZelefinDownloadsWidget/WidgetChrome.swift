import SwiftUI
import WidgetKit

/// Pieces every Home Screen widget shares.
enum WidgetChrome {
    static let background = Color(white: 0.06)
    static let headerHeight: CGFloat = 40

    /// With Clear or Tinted icons, iOS repaints a widget in one color from each view's opacity, which
    /// turns pictures and dark shading solid white. Full-color images are left as they are.
    @ViewBuilder
    static func fullColor(_ image: Image) -> some View {
        if #available(iOS 18.0, *) {
            image.resizable().widgetAccentedRenderingMode(.fullColor)
        } else {
            image.resizable()
        }
    }

    /// The white mark and name in the corner.
    static var brand: some View {
        HStack(spacing: 4) {
            fullColor(Image(uiImage: UIImage(named: "WidgetMark") ?? UIImage()))
                .scaledToFit()
                .frame(height: 17)
            Text("Zelefin")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
        }
        .opacity(0.9)
    }

    static func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white.opacity(0.6))
            .padding(.horizontal, 16)
    }
}
