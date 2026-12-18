#if os(tvOS)
import SwiftUI

/// Apple TV versions of the library Sort and Filter controls: real focusable pills in the page
/// instead of the phone's tiny icon pair, and full-screen panels with large rows instead of lists.

extension View {
    /// Liquid Glass on tvOS 26, with a plain material on anything older. `tint` colours the glass itself.
    @ViewBuilder
    func tvGlass<S: Shape>(_ shape: S, tint: Color? = nil) -> some View {
        if #available(tvOS 26, *) {
            if let tint {
                glassEffect(.regular.tint(tint), in: shape)
            } else {
                glassEffect(.regular, in: shape)
            }
        } else {
            background(.ultraThinMaterial, in: shape)
        }
    }
}

/// Glass shapes inside one container share a single glass layer instead of stacking on each other.
struct TVGlassContainer<Content: View>: View {
    var spacing: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        if #available(tvOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

enum TVCatalogMetrics {
    /// Same height as the search scope pills so every row of pills on a page lines up.
    static let pillHeight: CGFloat = 72
}

private struct TVGlassIfIdle: ViewModifier {
    var isIdle: Bool

    func body(content: Content) -> some View {
        if isIdle {
            content.tvGlass(Capsule(style: .continuous))
        } else {
            content
        }
    }
}

/// A square glass tile: icon over a label. Used for the Library page's shortcuts.
struct TVShortcutTileFace<Icon: View>: View {
    var title: String
    @ViewBuilder var icon: Icon

    var body: some View {
        VStack(spacing: 12) {
            icon
                .frame(height: 44)
            Text(title)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 12)
        // Tiles share the row equally, so it spans exactly the width of the library cards below.
        .frame(maxWidth: .infinity)
        .frame(height: 136)
        .tvGlass(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .modifier(TVLoginFocus(cornerRadius: 30))
    }
}

struct TVShortcutTile: View {
    var title: String
    var systemImage: String

    var body: some View {
        TVShortcutTileFace(title: title) {
            Image(systemName: systemImage)
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(.white)
                .symbolRenderingMode(.hierarchical)
        }
    }
}

/// A glass pill's face, for use as the label of a `NavigationLink` or `Button`.
struct TVPillLabel: View {
    var title: String
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 26, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 28, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 32)
        .frame(height: TVCatalogMetrics.pillHeight)
        .tvGlass(Capsule(style: .continuous))
        .modifier(TVLoginFocus(cornerRadius: 50))
    }
}

/// A pill button: grey when idle, white when `isActive`, ringed and lifted when focused.
struct TVCatalogPill: View {
    var title: String
    var systemImage: String? = nil
    var badge: Int = 0
    var isActive = false
    var compact = false
    /// Just the icon; the title still names the button for VoiceOver.
    var iconOnly = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: compact ? 9 : 12) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: compact ? 22 : 26, weight: .semibold))
                }
                if !(iconOnly && systemImage != nil) {
                    Text(title)
                        .font(.system(size: compact ? 23 : 28, weight: .semibold))
                        .lineLimit(1)
                }
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(isActive ? Color.white : Color.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(isActive ? Color.black : Color.white))
                }
            }
            .foregroundStyle(isActive ? Color.black : Color.white)
            .padding(.horizontal, iconOnly ? (compact ? 18 : 26) : (compact ? 20 : 32))
            .frame(height: compact ? 62 : TVCatalogMetrics.pillHeight)
            .background {
                if isActive {
                    Capsule(style: .continuous).fill(Color.white)
                }
            }
            .modifier(TVGlassIfIdle(isIdle: !isActive))
            .modifier(TVLoginFocus(cornerRadius: 50))
        }
        .buttonStyle(TVPlainButtonStyle())
        .accessibilityLabel(title)
    }
}

/// One pill that opens the combined Sort & Filter panel. It carries the number of filters in force.
struct TVFilterSortBar: View {
    var filterCount: Int
    var sortTitle: String
    var onSort: () -> Void
    var onFilter: () -> Void
    var compact = false

    var body: some View {
        HStack(spacing: 18) {
            TVCatalogPill(
                title: AppLanguage.string("tv.sort_filter", default: "Sort & Filter"),
                systemImage: "slider.horizontal.3",
                badge: filterCount,
                isActive: filterCount > 0,
                compact: compact,
                iconOnly: true,
                action: onFilter
            )
            .accessibilityValue(sortTitle)
        }
        .focusSection()
    }
}

/// Title row of a pushed library page, with its trailing controls at the right end.
struct TVPushedCatalogHeader<Trailing: View>: View {
    var title: String
    var trailing: Trailing
    @AppStorage(TVDockPosition.storageKey) private var dockPositionRaw = TVDockPosition.side.rawValue
    private var dockIsOnTop: Bool { TVDockPosition.resolve(dockPositionRaw) == .top }

    var body: some View {
        // The dock floats over a pushed page, as it does over the root catalog pages, so the title sits on the dock's
        // row. With the top dock, Sort & Filter lives in that row too (see `tvDockAccessory`).
        HStack(alignment: .center, spacing: 24) {
            Text(title)
                .font(.system(size: dockIsOnTop ? 44 : 48, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: dockIsOnTop ? 330 : nil, alignment: .leading)
            Spacer(minLength: 24)
            if !dockIsOnTop { trailing }
        }
        .frame(height: dockIsOnTop ? 80 : nil)
        .padding(.leading, dockIsOnTop ? 84 : TVHomeLayout.margin)
        .padding(.trailing, TVHomeLayout.margin)
        .padding(.top, dockIsOnTop ? 8 : 36)
        .padding(.bottom, dockIsOnTop ? 28 : 12)
        .frame(maxWidth: .infinity)
        .background(Color.zelefinPage)
        .focusSection()
    }
}


/// Lays chips out left to right and wraps them onto new lines.
struct TVFlowLayout: Layout {
    var spacing: CGFloat = 14

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 800
        return arrange(width: width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: .unspecified
            )
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}

/// A selectable chip: a soft capsule that fills with the accent colour when it is on.
struct TVChip: View {
    var title: String
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 26, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, 26)
                .padding(.vertical, 14)
                .tvGlass(Capsule(style: .continuous), tint: isOn ? Color.accentColor : nil)
                .modifier(TVLoginFocus(cornerRadius: 40))
        }
        .buttonStyle(TVPlainButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Sort and filter in one translucent panel on the right: chips for the common choices, and a
/// everything else in the same scroll: long lists (studios, tags, languages) show the first few chips and open out in place.
struct TVSortFilterPanel: View {
    @Binding var query: CatalogBrowseQuery
    var options: CatalogFilterOptions
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    /// Groups whose long lists the user has opened out in place.
    @State private var expanded: Set<String> = []
    private static let collapsedCount = 18

    private var sortFields: [CatalogSortField] {
        session.isSiloServer ? CatalogSortField.allCases.filter(\.isServedBySilo) : CatalogSortField.allCases
    }

    /// Years from the library, grouped by decade (newest first).
    private var decades: [(label: String, years: Set<Int>)] {
        let years = options.years.compactMap { Int($0.id) }
        let grouped = Dictionary(grouping: years) { $0 / 10 * 10 }
        return grouped.keys.sorted(by: >).map { ("\($0)s", Set(grouped[$0] ?? [])) }
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text(AppLanguage.string("tv.sort_filter", default: "Sort & Filter"))
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.bottom, 24)

                ScrollView {
                    VStack(alignment: .leading, spacing: 30) {
                        group(AppLanguage.string("ui.sort_by", default: "Sort By")) {
                            ForEach(sortFields) { field in
                                TVChip(title: field.title, isOn: query.sort == field) {
                                    query.sort = field
                                    if !field.allowsDirection { query.sortAscending = true }
                                }
                            }
                        }
                        if query.sort.allowsDirection {
                            group(AppLanguage.string("ui.order", default: "Order")) {
                                TVChip(title: AppLanguage.string("ui.ascending", default: "Ascending"), isOn: query.sortAscending) {
                                    query.sortAscending = true
                                }
                                TVChip(title: AppLanguage.string("ui.descending", default: "Descending"), isOn: !query.sortAscending) {
                                    query.sortAscending = false
                                }
                            }
                        }
                        group("Show") {
                            ForEach(CatalogStatusFilter.allCases, id: \.self) { status in
                                TVChip(title: status.title, isOn: query.statuses.contains(status)) {
                                    toggle(status, in: &query.statuses)
                                }
                            }
                        }
                        if !decades.isEmpty {
                            group("Decade") {
                                TVChip(title: "Any", isOn: query.years.isEmpty) { query.years = [] }
                                ForEach(decades, id: \.label) { decade in
                                    TVChip(title: decade.label, isOn: decade.years.isSubset(of: query.years)) {
                                        if decade.years.isSubset(of: query.years) {
                                            query.years.subtract(decade.years)
                                        } else {
                                            query.years.formUnion(decade.years)
                                        }
                                    }
                                }
                            }
                        }
                        choiceGroup("Genre", options.genres, selected: $query.genres)
                        choiceGroup("Rated", options.officialRatings, selected: $query.officialRatings)
                        // Silo's Jellyfin-compatible API ignores feature, video type, tag, and studio filters.
                        if !session.isSiloServer {
                            group("Features") {
                                ForEach(CatalogFeatureFilter.allCases, id: \.self) { feature in
                                    TVChip(title: feature.title, isOn: query.features.contains(feature)) {
                                        toggle(feature, in: &query.features)
                                    }
                                }
                            }
                            group("Video Type") {
                                ForEach(CatalogVideoKind.allCases, id: \.self) { kind in
                                    TVChip(title: kind.title, isOn: query.videoKinds.contains(kind)) {
                                        toggle(kind, in: &query.videoKinds)
                                    }
                                }
                            }
                            choiceGroup("Studio", options.studios, selected: $query.studios)
                            choiceGroup("Tags", options.tags, selected: $query.tags)
                        }
                        choiceGroup("Audio", options.languages, selected: $query.audioLanguages)
                        choiceGroup("Subtitles", options.languages, selected: $query.subtitleLanguages)
                    }
                    .padding(.vertical, 16)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .focusSection()

                HStack(spacing: 18) {
                    TVCatalogPill(title: AppLanguage.string("common.done", default: "Done"), isActive: true) { dismiss() }
                    if query.activeFilterCount > 0 {
                        TVCatalogPill(title: AppLanguage.string("common.clear", default: "Clear")) { query.clearFilters() }
                    }
                }
                .padding(.top, 24)
                .focusSection()
            }
            .padding(44)
            .frame(width: 940)
            .frame(maxHeight: .infinity)
            .tvGlass(RoundedRectangle(cornerRadius: 44, style: .continuous))
            .padding(.vertical, 50)
            .padding(.trailing, 60)
        }
        .presentationBackground(.clear)
        .preferredColorScheme(.dark)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white.opacity(0.6))
                .textCase(.uppercase)
            TVGlassContainer {
                TVFlowLayout { content() }
            }
        }
    }

    /// A group of chips from a server list. Long lists show the selected ones plus the first few, then
    /// a "Show all" chip that opens the rest in place, so nothing sits behind another screen.
    @ViewBuilder
    private func choiceGroup(_ title: String, _ choices: [CatalogFilterChoice], selected: Binding<Set<String>>) -> some View {
        if !choices.isEmpty {
            let isOpen = expanded.contains(title) || choices.count <= Self.collapsedCount
            let shown = isOpen
                ? choices
                : choices.enumerated().filter { $0.offset < Self.collapsedCount || selected.wrappedValue.contains($0.element.id) }.map(\.element)
            group(title) {
                ForEach(shown) { choice in
                    TVChip(title: choice.name, isOn: selected.wrappedValue.contains(choice.id)) {
                        toggle(choice.id, in: &selected.wrappedValue)
                    }
                }
                if !isOpen {
                    TVChip(title: "Show all \(choices.count)", isOn: false) { expanded.insert(title) }
                }
            }
        }
    }

    private func toggle<Value: Hashable>(_ value: Value, in set: inout Set<Value>) {
        if set.contains(value) {
            set.remove(value)
        } else {
            set.insert(value)
        }
    }
}
#endif
