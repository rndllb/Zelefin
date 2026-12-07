#if os(tvOS)
import SwiftUI

/// One stop in the Apple TV dock.
struct TVDockEntry<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    let systemImage: String
    var assetName: String?
}

/// Lets a page ask the dock for focus. Menu on a page's root does this, so the dock is one press
/// away from anywhere; a second Menu press leaves the app as it does on any tvOS root screen.
@MainActor
@Observable
final class TVDockFocusRouter {
    private(set) var requests = 0

    func requestDockFocus() {
        requests += 1
    }
}

private struct TVMenuReturnsToDock: ViewModifier {
    @Environment(TVDockFocusRouter.self) private var router: TVDockFocusRouter?

    func body(content: Content) -> some View {
        if let router {
            content.onExitCommand { router.requestDockFocus() }
        } else {
            content
        }
    }
}

extension View {
    /// Menu on this page's root moves focus to the dock. Pushed pages keep Menu as Back.
    func tvMenuReturnsToDock() -> some View {
        modifier(TVMenuReturnsToDock())
    }
}

enum TVDockLayoutMetrics {
    /// Gap between the side dock and page content: the TV safe-area margin.
    static let pageLeadingMargin: CGFloat = 80
}

/// Apple TV navigation that stays on screen: a dock down the left side, or a bar across the top.
/// The system tab bar hides itself once focus moves into a page, so Zelefin draws its own.
struct TVDockLayout<ID: Hashable, Content: View>: View {
    let entries: [TVDockEntry<ID>]
    @Binding var selection: ID
    @Binding var position: TVDockPosition
    /// These pages start right at the side dock and keep their own margins, so their artwork can touch the dock.
    var fullBleedPages: Set<ID> = []
    @ViewBuilder let content: (ID) -> Content

    @Environment(\.zelefinSurfaces) private var surfaces
    @FocusState private var focusedEntry: ID?
    @FocusState private var positionToggleFocused: Bool
    @State private var router = TVDockFocusRouter()

    var body: some View {
        Group {
            switch position {
            case .side:
                // The dock sits against the screen edge; pages keep the TV margin beside it.
                // Content can't draw past its page, so a full-bleed page has to start at the dock.
                HStack(spacing: 0) {
                    sideDock
                    page
                        .padding(.leading, fullBleedPages.contains(selection) ? 0 : TVDockLayoutMetrics.pageLeadingMargin)
                }
                .ignoresSafeArea(.container, edges: .leading)
            case .top:
                // Stacked: the page begins under the dock so overlay chrome (Search) cannot
                // collide with it. Heroes no longer paint under the capsule in this mode.
                VStack(spacing: 0) {
                    topDock
                    page
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(Color.zelefinPage.ignoresSafeArea())
        .environment(router)
        .animation(.easeInOut(duration: 0.28), value: position)
        .onChange(of: router.requests) { _, _ in
            focusedEntry = selection
        }
    }

    private var page: some View {
        content(selection)
            .id(selection)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .focusSection()
    }

    /// Compact rail: each page is an icon with its name underneath, on a full-height glass panel.
    private var sideDock: some View {
        VStack(spacing: 6) {
            ForEach(entries) { entry in
                dockButton(entry, style: .stacked)
            }
            Spacer(minLength: 0)
            // Profile, accounts and Settings live in the dock so every page has them.
            ProfileMenu(diameter: 48, showsGlassRing: false)
            // Liquid glass circle under the avatar, matched to its size.
            dockPositionToggle(chrome: .avatar)
                .padding(.top, 18)
                .padding(.bottom, 40)
        }
        .padding(.horizontal, 12)
        .padding(.top, 28)
        .frame(width: 118)
        .frame(maxHeight: .infinity)
        .background { sideDockBackground }
        .focusSection()
    }

    /// The rail runs the full height of the screen and meets its left edge, square cornered.
    /// It carries the Settings pages' backdrop: the canvas surface with the accent colour
    /// radiating from the top leading corner, plus a hairline edge.
    private var sideDockBackground: some View {
        let shape = Rectangle()
        return ZStack {
            shape.fill(surfaces.canvas)
            // Same gradient effect as the Settings backdrop.
            shape.fill(
                RadialGradient(
                    colors: [Color.accentColor.opacity(0.30), .clear],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: 1100
                )
            )
            shape.strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.32), Color.white.opacity(0.08)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
        }
        .ignoresSafeArea()
    }

    /// Floating Liquid Glass capsule centred above the page, like the iPad top dock.
    private var topDock: some View {
        ViewThatFits(in: .horizontal) {
            topCapsule
            ScrollView(.horizontal, showsIndicators: false) {
                topCapsule
            }
            .scrollClipDisabled()
        }
        .padding(.horizontal, 60)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .trailing) {
            ProfileMenu(diameter: 60)
                .padding(.trailing, 60)
        }
        .focusSection()
    }

    private var topCapsule: some View {
        HStack(spacing: 8) {
            // Same capsule as the tabs — leftmost, next to Home.
            dockPositionToggle(chrome: .inCapsule)
            ForEach(entries) { entry in
                dockButton(entry, style: .inline)
            }
        }
        .padding(8)
        .zelefinLiquidGlassCapsule(interactive: false)
        .frame(maxWidth: .infinity)
    }

    private func dockButton(_ entry: TVDockEntry<ID>, style: TVDockLabel<ID>.Style) -> some View {
        Button {
            selection = entry.id
        } label: {
            TVDockLabel(entry: entry, isSelected: entry.id == selection, style: style)
        }
        .buttonStyle(TVDockButtonStyle())
        .focused($focusedEntry, equals: entry.id)
        .accessibilityLabel(entry.title)
    }

    /// Flips between the side rail and the top capsule — same job as iPad's adaptable tab bar control.
    private func dockPositionToggle(chrome: TVDockPositionToggleLabel.Chrome) -> some View {
        Button {
            position = position.toggled
        } label: {
            TVDockPositionToggleLabel(position: position, chrome: chrome)
        }
        .buttonStyle(TVDockButtonStyle())
        .focused($positionToggleFocused)
        .accessibilityLabel(position.toggleAccessibilityLabel)
    }
}

/// No system focus platter: the label draws its own highlight so the dock matches the rest of the app.
private struct TVDockButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Icon control that switches dock placement — glass circle under the avatar, or inline in the top capsule.
private struct TVDockPositionToggleLabel: View {
    enum Chrome {
        /// Liquid glass circle under the side-dock avatar, same diameter.
        case avatar
        /// Icon cell inside the top capsule, same height as the tab pills.
        case inCapsule
    }

    let position: TVDockPosition
    let chrome: Chrome
    @Environment(\.isFocused) private var isFocused

    private var avatarDiameter: CGFloat { 48 }

    var body: some View {
        content
            .foregroundStyle(isFocused ? Color.black : Color.white.opacity(0.78))
            .background {
                if isFocused {
                    shape.fill(LinearGradient.zelefinAccentFocus)
                }
            }
            .scaleEffect(isFocused ? 1.06 : 1)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }

    @ViewBuilder
    private var content: some View {
        switch chrome {
        case .avatar:
            Image(systemName: position.toggleSystemImage)
                .font(.system(size: 20, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .frame(width: avatarDiameter, height: avatarDiameter)
                .background {
                    if isFocused {
                        Circle().fill(LinearGradient.zelefinAccentFocus)
                    }
                }
                .zelefinLiquidGlassCircle(interactive: false)
        case .inCapsule:
            Image(systemName: position.toggleSystemImage)
                .font(.system(size: 28, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .frame(width: 32, height: 32)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
        }
    }

    private var shape: AnyShape {
        switch chrome {
        case .avatar: AnyShape(Circle())
        case .inCapsule: AnyShape(Capsule())
        }
    }
}

private struct TVDockLabel<ID: Hashable>: View {
    enum Style {
        /// Icon with its name underneath (side rail).
        case stacked
        /// Icon and name on one line (top capsule).
        case inline
    }

    let entry: TVDockEntry<ID>
    let isSelected: Bool
    let style: Style
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        content
            .foregroundStyle(foreground)
            .background {
                if isFocused {
                    shape.fill(LinearGradient.zelefinAccentFocus)
                } else if isSelected {
                    shape.fill(Color.accentColor.opacity(0.18))
                }
            }
            .scaleEffect(isFocused ? 1.06 : 1)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }

    @ViewBuilder
    private var content: some View {
        switch style {
        case .stacked:
            VStack(spacing: 5) {
                TabBarIcon(
                    assetName: entry.assetName,
                    systemImage: entry.systemImage,
                    isSelected: isSelected,
                    side: 28
                )
                Text(entry.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        case .inline:
            HStack(spacing: 14) {
                TabBarIcon(
                    assetName: entry.assetName,
                    systemImage: entry.systemImage,
                    isSelected: isSelected,
                    side: 32
                )
                Text(entry.title)
                    .font(.system(size: 28, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
    }

    private var shape: AnyShape {
        switch style {
        case .stacked: AnyShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        case .inline: AnyShape(Capsule())
        }
    }

    private var foreground: Color {
        if isFocused { return .black }
        return isSelected ? .accentColor : Color.white.opacity(0.78)
    }
}
#endif
