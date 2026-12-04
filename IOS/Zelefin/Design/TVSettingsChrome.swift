#if os(tvOS)
import SwiftUI

/// Apple TV settings page: a title panel on the left and the page's rows on the right, the way
/// tvOS Settings is laid out. Every settings page goes through `zelefinSettingsChrome`, so this
/// gives all of them the same full-screen shape.
struct TVSettingsPaneChrome: ViewModifier {
    let title: String
    let systemImage: String
    var subtitle: String?
    var avatarURL: URL?
    @Environment(\.zelefinSurfaces) private var surfaces

    func body(content: Content) -> some View {
        HStack(alignment: .top, spacing: 24) {
            panel
                .frame(width: 520)
                .frame(maxHeight: .infinity)
            content
                .scrollClipDisabled()
                .dynamicTypeSize(.xLarge)
                .pickerStyle(.navigationLink)
                .textFieldStyle(.plain)
                .environment(\.defaultMinListRowHeight, 96)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .focusSection()
        }
        .background { backdrop }
    }

    private var backdrop: some View {
        ZStack {
            surfaces.canvas
            RadialGradient(
                colors: [Color.accentColor.opacity(0.30), .clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 1100
            )
        }
        .ignoresSafeArea()
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer(minLength: 0)
            badge
            Text(title)
                .font(.system(size: 66, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var badge: some View {
        if let avatarURL {
            UserAvatarView(url: avatarURL, diameter: 190)
                .overlay { Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 2) }
        } else {
            Image(systemName: systemImage)
                .font(.system(size: 66, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 148, height: 148)
                .background(
                    LinearGradient(
                        colors: [Color.accentColor, Color.accentColor.opacity(0.62)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 38, style: .continuous)
                )
        }
    }
}
#endif
