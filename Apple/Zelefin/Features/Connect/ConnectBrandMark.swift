import SwiftUI

/// The isometric Z from the app icon, shown on the sign-in canvas.
struct ConnectBrandMark: View {
    var size: CGFloat = 168

    var body: some View {
        Image("ZelefinMark")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Session restore and other full-screen waits. Matches the launch mark on black.
struct ZelefinLoadingView: View {
    var message: String? = nil
    var markSize: CGFloat = 168

    var body: some View {
        ZStack {
            LoginPalette.canvas.ignoresSafeArea()
            LoginCanvasGlow(isRegularWidth: false)
            VStack(spacing: 20) {
                ConnectBrandMark(size: markSize)
                if let message {
                    Text(message)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(LoginPalette.secondaryText)
                }
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message ?? AppLanguage.string("common.loading", default: "Loading"))
    }
}

/// Which kind of server the sign-in form is for. Silo uses its own sign-in and household
/// profiles; everything after that runs on its Jellyfin-compatible API. Emby runs on Emby's own API.
enum SignInServerType: String, CaseIterable, Sendable {
    case jellyfin
    case silo
    case emby
    case evey

    var title: String {
        switch self {
        case .jellyfin: "Jellyfin"
        case .silo: "Silo"
        case .emby: "Emby"
        case .evey: "Evey"
        }
    }

    fileprivate var logoName: String {
        switch self {
        case .jellyfin: "JellyfinLogo"
        case .silo: "SiloLogo"
        case .emby: "EmbyLogo"
        case .evey: "EveyLogo"
        }
    }

    fileprivate func logoPadding(tileSize: CGFloat) -> CGFloat {
        switch self {
        case .jellyfin: tileSize * 0.22
        case .silo: tileSize * 0.18
        case .emby: tileSize * 0.24
        case .evey: tileSize * 0.2
        }
    }
}

/// Rounded-square Jellyfin / Silo / Emby marks under the Zelefin logo.
struct ConnectBackendPicker: View {
    @Binding var selection: SignInServerType
    var tileSize: CGFloat = 86
    /// Apple TV pins the row to the leading edge of a wide column. iPhone and iPad keep it centered.
    var pinsLeading = false

    var body: some View {
        // Four full-size tiles are wider than a phone, so take the largest row that fits. A row that
        // overflows stretches the whole sign-in column past both edges of the screen.
        ViewThatFits(in: .horizontal) {
            row(tileSize: tileSize, spacing: 18)
            row(tileSize: tileSize - 10, spacing: 14)
            row(tileSize: tileSize - 18, spacing: 14)
            row(tileSize: tileSize - 28, spacing: 8)
        }
        .frame(maxWidth: .infinity, alignment: pinsLeading ? .leading : .center)
    }

    private func row(tileSize: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            tile(.jellyfin, tileSize: tileSize)
            tile(.silo, tileSize: tileSize)
            tile(.emby, tileSize: tileSize)
            tile(.evey, tileSize: tileSize)
        }
    }

    private func tile(_ backend: SignInServerType, tileSize: CGFloat) -> some View {
        let selected = selection == backend
        return Button {
            selection = backend
        } label: {
            VStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: tileSize * 0.24, style: .continuous)
                                .fill(Color.white.opacity(selected ? 0.16 : 0.08))
                    RoundedRectangle(cornerRadius: tileSize * 0.24, style: .continuous)
                        .strokeBorder(Color.white.opacity(selected ? 0.9 : 0.22), lineWidth: selected ? 1.5 : 1)
                    Image(backend.logoName)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .padding(backend.logoPadding(tileSize: tileSize))
                        .foregroundStyle(Color.white.opacity(backend == .silo ? 1 : 0.72))
                }
                .frame(width: tileSize, height: tileSize)
                #if os(tvOS)
                .modifier(TVLoginFocus(cornerRadius: tileSize * 0.24))
                #endif

                Text(backend.title.uppercased())
                    #if os(tvOS)
                    .font(.system(size: 15, weight: .bold))
                    #else
                    .font(.caption2.weight(.bold))
                    #endif
                    .tracking(1.0)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(selected ? LoginPalette.primaryText : LoginPalette.captionText)
            }
        }
        #if os(tvOS)
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        #else
        .buttonStyle(.plain)
        #endif
        .accessibilityLabel(backend.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(AppLanguage.string("ui.use_this_server_type_to_sign_in", default: "Use this server type to sign in"))
    }
}

#if os(tvOS)
/// Plain buttons on tvOS still paint the system glass platter when focused. This style draws nothing.
struct TVPlainButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

/// Lift and halo for the focused sign-in control. Read inside a button label, where `isFocused` is set.
struct TVLoginFocus: ViewModifier {
    @Environment(\.isFocused) private var isFocused
    var cornerRadius: CGFloat = PosterMetrics.cornerRadius

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: isFocused ? 3 : 0)
            )
            .scaleEffect(isFocused ? 1.04 : 1)
            .animation(.easeOut(duration: 0.16), value: isFocused)
    }
}
#endif
