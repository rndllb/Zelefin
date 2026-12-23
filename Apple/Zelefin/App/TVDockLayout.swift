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

/// A detail page reports itself, so the top dock can float over its hero on every page, not just Home.
struct TVDetailShownKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension View {
    /// Marks this page as a detail page: the Apple TV top dock floats over it.
    func tvDockFloatsOverPage() -> some View {
        preference(key: TVDetailShownKey.self, value: true)
    }
}

/// A title's own page reports itself, so the dock drops the Sort & Filter control of the page under it.
struct TVTitleShownKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension View {
    func tvDockHidesAccessory() -> some View {
        preference(key: TVTitleShownKey.self, value: true)
    }
}

/// A page's Sort & Filter control, handed to the top dock so it sits in the dock's own row, between the capsule and
/// the profile button, and focus moves across it like any other dock stop.
struct TVDockAccessory: Equatable {
    var filterCount: Int
    var sortTitle: String
    var action: () -> Void

    static func == (lhs: TVDockAccessory, rhs: TVDockAccessory) -> Bool {
        lhs.filterCount == rhs.filterCount && lhs.sortTitle == rhs.sortTitle
    }
}

struct TVDockAccessoryKey: PreferenceKey {
    nonisolated(unsafe) static let defaultValue: TVDockAccessory? = nil
    static func reduce(value: inout TVDockAccessory?, nextValue: () -> TVDockAccessory?) {
        value = nextValue() ?? value
    }
}

extension View {
    /// Offers a Sort & Filter control to the Apple TV top dock (ignored by the side dock).
    func tvDockAccessory(filterCount: Int, sortTitle: String, action: @escaping () -> Void) -> some View {
        preference(key: TVDockAccessoryKey.self, value: TVDockAccessory(filterCount: filterCount, sortTitle: sortTitle, action: action))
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
    /// Top-dock mode only: pages with a hero that should start at the top of the screen, behind the capsule.
    var topOverlayPages: Set<ID> = []
    /// Top-dock mode only: the only pages that begin below the capsule. Every other page runs behind it.
    var topStackedPages: Set<ID> = []
    @ViewBuilder let content: (ID) -> Content

    @Environment(\.zelefinSurfaces) private var surfaces
    @FocusState private var focusedEntry: ID?
    @FocusState private var positionToggleFocused: Bool
    @State private var router = TVDockFocusRouter()
    @State private var shownBackdropPage: String?
    /// Set while a detail page is open on the current page, so the dock floats over its hero as it does from Home.
    @State private var detailShown = false
    @State private var accessory: TVDockAccessory?
    @State private var titleShown = false
    @State private var dockHeight: CGFloat = 96
    /// Set on Home, where the dock takes the featured banner's color.
    @State private var featuredHex: String?

    var body: some View {
        Group {
            switch position {
            case .side:
                // The dock sits against the screen edge; pages keep the TV margin beside it.
                // Content can't draw past its page, so a full-bleed page has to start at the dock.
                HStack(spacing: 0) {
                    sideDock
                        .modifier(TVLocalAccent(hex: featuredHex))
                    page
                        .padding(.leading, fullBleedPages.contains(selection) ? 0 : TVDockLayoutMetrics.pageLeadingMargin)
                }
                .ignoresSafeArea(.container, edges: .leading)
            case .top:
                // One structure for every page, so opening a detail page never rebuilds the stack (that would pop it).
                // Floating pages (Home) and any opened detail page run behind the glass capsule. Stacked pages begin
                // under it: they are padded by the dock's height so overlay chrome (Search) cannot collide with it.
                let stacked = topStackedPages.contains(selection) && !detailShown
                page
                    .environment(\.zelefinBackdropInherited, stacked)
                    // An overlay, not a safe-area inset: pages that ignore the top safe area (Library, Search, hero
                    // pages) would otherwise slide under the dock. Stacked pages are padded by the dock's height instead.
                    .padding(.top, stacked ? dockHeight : 0)
                    .overlay(alignment: .top) {
                        topDock
                            .modifier(TVLocalAccent(hex: detailShown ? nil : featuredHex))
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dockHeight = $0 }
                    }
                    // The picture is drawn once behind both the dock and the page, so the dock sits on it; a stacked
                    // page reports which picture is its own and draws nothing itself.
                    .background {
                        PageBackdropBackground(page: shownBackdropPage ?? "dock:\(String(describing: selection))")
                            .environment(\.zelefinBackdropInherited, false)
                    }
                    .onPreferenceChange(PageBackdropPageKey.self) { shownBackdropPage = $0 }
                    .onPreferenceChange(TVDetailShownKey.self) { detailShown = $0 }
                    .onPreferenceChange(TVDockAccessoryKey.self) { accessory = $0 }
                    .onPreferenceChange(TVTitleShownKey.self) { titleShown = $0 }
            }
        }
        .onPreferenceChange(TVFeaturedColorKey.self) { featuredHex = $0 }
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
            ProfileMenu(diameter: 48, showsGlassRing: false, vertical: true)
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

    /// Full-height rail against the left edge: flat accent canvas, thin edge.
    private var sideDockBackground: some View {
        Rectangle()
            .fill(surfaces.canvas)
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(Color.accentColor.opacity(0.28))
                    .frame(width: 1)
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
        // Always its natural height, whether it floats over Home or sits above another page.
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .trailing) {
            HStack(spacing: 24) {
                if let accessory, !titleShown {
                    TVFilterSortBar(
                        filterCount: accessory.filterCount,
                        sortTitle: accessory.sortTitle,
                        onSort: accessory.action,
                        onFilter: accessory.action,
                        compact: true
                    )
                }
                ProfileMenu(diameter: 60)
            }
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
        case .stacked: AnyShape(RoundedRectangle(cornerRadius: PosterMetrics.thumbCornerRadius, style: .continuous))
        case .inline: AnyShape(Capsule())
        }
    }

    private var foreground: Color {
        if isFocused { return .black }
        return isSelected ? .accentColor : Color.white.opacity(0.78)
    }
}
#endif
