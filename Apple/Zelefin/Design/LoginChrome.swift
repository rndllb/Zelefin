import SwiftUI
import UIKit

/// Shared sign-in canvas colors.
/// Sign-in colours, taken from the Zelefin icon: its navy ground and the iridescent faces of the mark.
enum LoginPalette {
    /// The icon background: navy #040E22 at the bottom rising to #0D2347.
    static let canvas = Color(red: 0.016, green: 0.055, blue: 0.133)
    static let canvasTop = Color(red: 0.051, green: 0.137, blue: 0.278)
    static let lavender = Color(red: 0.70, green: 0.55, blue: 0.78)
    static let sky = Color(red: 0.57, green: 0.70, blue: 0.91)
    static let periwinkle = Color(red: 0.60, green: 0.59, blue: 0.82)
    static let primaryText = Color.white
    static let secondaryText = Color.white.opacity(0.72)
    static let captionText = Color.white.opacity(0.55)
    static let iconTint = Color.white.opacity(0.55)
    static let fieldValue = Color.white
    static let divider = Color.white.opacity(0.12)
    static let actionLabel = canvas
    static let success = Color(red: 0.22, green: 0.78, blue: 0.42)
    static let failure = Color(red: 1, green: 0.38, blue: 0.38)
}

struct LoginCanvasGlow: View, Equatable {
    var isRegularWidth: Bool

    var body: some View {
        GeometryReader { geo in
            let endRadius = isRegularWidth
                ? hypot(geo.size.width / 2, geo.size.height)
                : max(geo.size.width * 0.72, 220)

            RadialGradient(
                colors: [
                    LoginPalette.canvasTop,
                    LoginPalette.canvas
                ],
                center: .top,
                startRadius: 12,
                endRadius: endRadius
            )
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The sign-in buttons take the shape and motion of zelefin.app's TestFlight button: a pill with an
/// arrow knob, filled with a slowly sliding iridescent gradient.
struct LoginActionButtonStyle: ViewModifier {
    var knob = "arrow.up.right"

    func body(content: Content) -> some View {
        content
            .foregroundStyle(LoginPalette.actionLabel)
            .modifier(LoginPill(prominent: true, knob: knob))
    }
}

/// The website's glass button, for the choices beside the main one.
struct LoginSecondaryButtonStyle: ViewModifier {
    var knob = "arrow.up.right"

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .modifier(LoginPill(prominent: false, knob: knob))
    }
}

/// The pill and its knob, for buttons that color their own label.
struct LoginPill: ViewModifier {
    var prominent: Bool
    var knob = "arrow.up.right"
    @State private var isHovered = false

    private static let knobSize: CGFloat = 34
    private static let inset: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity)
            // Room for the knob, matched on the leading side so the label stays centered.
            .padding(.horizontal, Self.knobSize + Self.inset)
            .padding(.vertical, Self.inset)
            .frame(minHeight: Self.knobSize + Self.inset * 2)
            .background {
                if prominent {
                    LoginHoloFill()
                        .overlay(LoginGrain())
                        .compositingGroup()
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 8)
                } else {
                    Capsule()
                        .fill(Color.white.opacity(0.05))
                        .overlay(LoginGrain().clipShape(Capsule()))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                }
            }
            .overlay(alignment: .trailing) {
                Image(systemName: knob)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: Self.knobSize, height: Self.knobSize)
                    .background(
                        Circle().fill(prominent ? LoginPalette.actionLabel.opacity(0.12) : Color.white.opacity(0.1))
                    )
                    .scaleEffect(isHovered ? 1.06 : 1)
                    .offset(x: isHovered ? 2 : 0, y: isHovered ? -1 : 0)
                    .padding(.trailing, Self.inset)
                    .accessibilityHidden(true)
            }
            .contentShape(Capsule())
            #if !os(tvOS)
            .onHover { hovering in
                withAnimation(LoginMotion.press) { isHovered = hovering }
            }
            #endif
    }
}

enum LoginMotion {
    static let press = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.6)
}

/// Shrinks the pill slightly while pressed, as the website does.
struct LoginPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(LoginMotion.press, value: configuration.isPressed)
    }
}

/// The website's film grain: fine white noise blended over the fill.
private struct LoginGrain: View {
    var body: some View {
        Image("PillGrain")
            .resizable(resizingMode: .tile)
            .blendMode(.overlay)
            .opacity(0.24)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The website's `--holo` gradient, 2.2 times the button's width, sliding end to end and back every 9 s.
private struct LoginHoloFill: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var slid = false

    private static let peach = Color(red: 0.965, green: 0.824, blue: 0.698)
    private static let gradient = Gradient(stops: [
        .init(color: peach, location: 0),
        .init(color: Color(red: 0.941, green: 0.706, blue: 0.824), location: 0.22),
        .init(color: LoginPalette.lavender, location: 0.44),
        .init(color: LoginPalette.sky, location: 0.66),
        .init(color: Color(red: 0.624, green: 0.890, blue: 0.839), location: 0.86),
        .init(color: peach, location: 1)
    ])

    var body: some View {
        GeometryReader { geometry in
            LinearGradient(
                gradient: Self.gradient,
                startPoint: UnitPoint(x: 0, y: 0.35),
                endPoint: UnitPoint(x: 1, y: 0.65)
            )
            .frame(width: geometry.size.width * 2.2)
            .offset(x: slid ? -geometry.size.width * 1.2 : 0)
            .animation(
                .timingCurve(0.32, 0.72, 0, 1, duration: 9).repeatForever(autoreverses: true),
                value: slid
            )
        }
        .onAppear { slid = !reduceMotion }
    }
}

struct LoginCardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                PosterMetrics.shape
                    .fill(Color.white.opacity(0.08))
            )
            .overlay(
                PosterMetrics.shape
                    .strokeBorder(LoginPalette.divider, lineWidth: 1)
            )
    }
}

enum SettingsChrome {
    static var cardInsets: EdgeInsets {
        EdgeInsets(top: 6, leading: 4, bottom: 10, trailing: 4)
    }

    static var heroInsets: EdgeInsets {
        EdgeInsets(top: 8, leading: 4, bottom: 20, trailing: 4)
    }
}

extension View {
    func settingsLoginCard() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(LoginCardBackground())
    }

    func settingsCardRow() -> some View {
        self
    }

    func settingsHeroRow() -> some View {
        self
            .listRowBackground(Color.clear)
    }
}

struct SettingsFieldLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

struct SettingsCardDivider: View {
    var body: some View {
        EmptyView()
    }
}

struct SettingsPrimaryButton: View {
    let title: String
    var isBusy = false
    var enabled = true
    var prominent = false
    let action: () -> Void

    var body: some View {
        if prominent {
            Button(action: action) {
                HStack {
                    Spacer(minLength: 0)
                    if isBusy {
                        ProgressView()
                            .tint(LoginPalette.actionLabel)
                    } else {
                        Text(title)
                            .font(.caption.weight(.bold))
                            .tracking(0.8)
                    }
                    Spacer(minLength: 0)
                }
                .modifier(LoginActionButtonStyle())
            }
            .buttonStyle(LoginPressStyle())
            .disabled(!enabled || isBusy)
            .opacity(!enabled || isBusy ? 0.42 : 1)
            .accessibilityLabel(title)
        } else {
            Button(action: action) {
                HStack {
                    if isBusy {
                        ProgressView()
                    }
                    Text(title)
                }
            }
            .disabled(!enabled || isBusy)
            .accessibilityLabel(title)
        }
    }
}

struct SettingsSecondaryButton: View {
    let title: String
    var role: ButtonRole?
    var enabled = true
    var prominent = false
    var knob = "arrow.up.right"
    let action: () -> Void

    var body: some View {
        if prominent {
            Button(role: role, action: action) {
                HStack {
                    Spacer(minLength: 0)
                    Text(title)
                        .font(.caption.weight(.bold))
                        .tracking(0.8)
                    Spacer(minLength: 0)
                }
                .modifier(LoginSecondaryButtonStyle(knob: knob))
            }
            .buttonStyle(LoginPressStyle())
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.42)
            .accessibilityLabel(title)
        } else {
            Button(role: role, action: action) {
                Text(title)
            }
            .disabled(!enabled)
            .accessibilityLabel(title)
        }
    }
}

struct SettingsStatusText: View {
    let text: String
    var isError = false

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(isError ? Color.red : .secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsChip: View {
    var icon: String?
    let leading: String
    var trailing: String?

    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(leading)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }
}

struct SettingsCameraBadge: View {
    var body: some View {
        Image(systemName: "camera.fill")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 32, height: 32)
            .background(Circle().fill(.white))
            .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
    }
}

struct SettingsHeroGlyph: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 36, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 72, height: 72)
            .background(Color.secondary.opacity(0.14))
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

struct SettingsInfoRow: View {
    let label: String
    let value: String

    var body: some View {
        LabeledContent(label, value: value)
    }
}

struct SettingsLabeledField<Content: View>: View {
    let label: String
    var systemImage: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        LabeledContent(label) {
            content()
        }
        .accessibilityLabel(label)
        .accessibilityHint(systemImage)
    }
}

struct SettingsStatusValue: View {
    let text: String
    var isPositive = false

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(isPositive ? .secondary : .tertiary)
    }
}

struct SettingsStackedRow: View {
    let title: String
    var subtitle: String = ""
    var caption: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !caption.isEmpty {
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([title, subtitle, caption].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

struct SettingsChevron: View {
    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}

struct SettingsNavRow: View {
    let title: String
    let systemImage: String
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(.tint)
                .frame(width: 28, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(subtitle.map { "\(title), \($0)" } ?? title)
    }
}

struct SettingsPersonRow: View {
    let name: String
    let subtitle: String
    var avatarURL: URL?
    var localImage: UIImage? = nil
    var showsChevron = true

    var body: some View {
        HStack(spacing: 14) {
            UserAvatarView(url: avatarURL, localImage: localImage, diameter: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.body)
                    .foregroundStyle(.primary)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if showsChevron {
                SettingsChevron()
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(subtitle.isEmpty ? name : "\(name), \(subtitle)")
    }
}
