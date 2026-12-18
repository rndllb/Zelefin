import SwiftUI
import UIKit

struct CatalogFilterSortButtons: View {
    var filterCount: Int
    var sortTitle: String
    var onSort: () -> Void
    var onFilter: () -> Void
    /// Apple TV: a smaller pill that fits in the dock's row.
    var compact = false

    var body: some View {
        #if os(tvOS)
        TVFilterSortBar(filterCount: filterCount, sortTitle: sortTitle, onSort: onSort, onFilter: onFilter, compact: compact)
        #else
        ZelefinGlassPillCluster {
            ZelefinPillIconSegment(
                systemImage: "arrow.up.arrow.down",
                accessibilityLabel: AppLanguage.string("settings.sort", default: "Sort"),
                accessibilityValue: sortTitle,
                action: onSort
            )
            ZelefinGlassPillDivider()
            ZelefinPillIconSegment(
                systemImage: "line.3.horizontal.decrease",
                accessibilityLabel: AppLanguage.string("settings.filters", default: "Filters"),
                accessibilityValue: filterCount == 0 ? "Off" : "\(filterCount) selected",
                badge: filterCount,
                action: onFilter
            )
        }
        #endif
    }
}

struct CatalogFilterButton: View {
    var filterCount: Int
    var onFilter: () -> Void

    var body: some View {
        #if os(tvOS)
        TVCatalogPill(
            title: AppLanguage.string("settings.filters", default: "Filters"),
            systemImage: "line.3.horizontal.decrease",
            badge: filterCount,
            isActive: filterCount > 0,
            iconOnly: true,
            action: onFilter
        )
        #else
        ZelefinGlassPillCluster {
            ZelefinPillIconSegment(
                systemImage: "line.3.horizontal.decrease",
                accessibilityLabel: AppLanguage.string("settings.filters", default: "Filters"),
                accessibilityValue: filterCount == 0 ? "Off" : "\(filterCount) selected",
                badge: filterCount,
                action: onFilter
            )
        }
        #endif
    }
}

struct ZelefinPillIconSegment<Icon: View>: View {
    var accessibilityLabel: String
    var accessibilityValue: String = ""
    var badge: Int = 0
    var isEnabled: Bool = true
    var action: () -> Void
    var icon: Icon

    init(
        accessibilityLabel: String,
        accessibilityValue: String = "",
        badge: Int = 0,
        isEnabled: Bool = true,
        action: @escaping () -> Void,
        @ViewBuilder icon: () -> Icon
    ) {
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityValue = accessibilityValue
        self.badge = badge
        self.isEnabled = isEnabled
        self.action = action
        self.icon = icon()
    }

    var body: some View {
        icon
            .frame(width: ZelefinPillMetrics.iconFrame, height: ZelefinPillMetrics.iconFrame)
            .frame(width: ZelefinPillMetrics.iconSegmentWidth, height: ZelefinPillMetrics.height)
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(.white))
                        .offset(x: 2, y: 2)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .allowsHitTesting(false)
            .overlay {
                CatalogChromeHitButton(
                    accessibilityLabel: accessibilityLabel,
                    accessibilityValue: accessibilityValue,
                    action: { if isEnabled { action() } }
                )
            }
            .opacity(isEnabled ? 1 : 0.4)
    }
}

extension ZelefinPillIconSegment where Icon == ZelefinPillSymbol {
    init(
        systemImage: String,
        accessibilityLabel: String,
        accessibilityValue: String = "",
        badge: Int = 0,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.init(
            accessibilityLabel: accessibilityLabel,
            accessibilityValue: accessibilityValue,
            badge: badge,
            isEnabled: isEnabled,
            action: action
        ) {
            ZelefinPillSymbol(systemImage: systemImage)
        }
    }
}

private struct ZelefinPillSymbol: View {
    var systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: ZelefinPillMetrics.iconPointSize, weight: .semibold))
            .imageScale(.medium)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(.white)
    }
}

/// Liquid Glass and the iPad top tab bar swallow SwiftUI `Button` taps in the
/// floating header. A clear UIKit control is the same hit target as the profile menu.
private struct CatalogChromeHitButton: UIViewRepresentable {
    var accessibilityLabel: String
    var accessibilityValue: String
    var action: () -> Void

    func makeUIView(context: Context) -> CatalogChromeHitUIButton {
        let button = CatalogChromeHitUIButton(type: .custom)
        button.backgroundColor = .clear
        button.accessibilityLabel = accessibilityLabel
        button.accessibilityValue = accessibilityValue
        context.coordinator.install(on: button)
        return button
    }

    func updateUIView(_ button: CatalogChromeHitUIButton, context: Context) {
        context.coordinator.action = action
        button.accessibilityLabel = accessibilityLabel
        button.accessibilityValue = accessibilityValue
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: CatalogChromeHitUIButton, context: Context) -> CGSize? {
        CGSize(
            width: proposal.width ?? ZelefinPillMetrics.iconSegmentWidth,
            height: proposal.height ?? ZelefinPillMetrics.height
        )
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    @MainActor
    final class Coordinator {
        var action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        func install(on button: UIButton) {
            let work = CatalogChromeHitAction { [weak self] in
                self?.action()
            }
            nonisolated(unsafe) let handler: (UIAction) -> Void = { _ in
                work.run()
            }
            let action = UIAction(handler: handler)
            button.addAction(action, for: .touchUpInside)
        }
    }
}

private final class CatalogChromeHitAction: @unchecked Sendable {
    private let perform: @MainActor () -> Void

    init(_ perform: @escaping @MainActor () -> Void) {
        self.perform = perform
    }

    func run() {
        Task { @MainActor in
            perform()
        }
    }
}

private final class CatalogChromeHitUIButton: UIButton {
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    }
}

extension View {
    func catalogFilterSheets(
        query: Binding<CatalogBrowseQuery>,
        options: CatalogFilterOptions,
        showFilters: Binding<Bool>,
        showSort: Binding<Bool>
    ) -> some View {
        #if os(tvOS)
        // A tvOS sheet is a narrow floating card that draws the toolbar over the list; these use the whole screen.
        // One panel for both: the page has a single Sort & Filter button.
        self
            .fullScreenCover(isPresented: Binding(
                get: { showFilters.wrappedValue || showSort.wrappedValue },
                set: { open in
                    if !open {
                        showFilters.wrappedValue = false
                        showSort.wrappedValue = false
                    }
                }
            )) {
                TVSortFilterPanel(query: query, options: options)
            }
        #else
        self
            .sheet(isPresented: showFilters) {
                CatalogFilterSheet(query: query, options: options)
            }
            .sheet(isPresented: showSort) {
                CatalogSortSheet(query: query)
            }
        #endif
    }

    func catalogFilterSortToolbar(
        filterCount: Int,
        sortTitle: String,
        showFilters: Binding<Bool>,
        showSort: Binding<Bool>
    ) -> some View {
        toolbar {
            ToolbarItem(placement: .primaryAction) {
                CatalogFilterSortButtons(
                    filterCount: filterCount,
                    sortTitle: sortTitle,
                    onSort: { showSort.wrappedValue = true },
                    onFilter: { showFilters.wrappedValue = true }
                )
                .fixedSize()
                .imageScale(.medium)
                .controlSize(.regular)
            }
            .catalogToolbarHidesSystemBackground()
        }
    }
}

extension View {
    /// Pushed grid pages. iPhone keeps the system bar and its inline title. iPad overlays back and
    /// trailing controls on the floating tab bar's row instead: a system bar there wraps the title and
    /// items onto a second row under the tabs whenever they do not fit beside them.
    @MainActor
    @ViewBuilder
    func catalogPushedChrome<Trailing: View>(
        title: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        #if os(tvOS)
        // Apple TV has no usable navigation bar for this: the title and controls sit in the page.
        safeAreaInset(edge: .top, spacing: 0) {
            TVPushedCatalogHeader(title: title, trailing: trailing())
        }
        .tvDockFloatsOverPage()
        #else
        if RootPageChrome.usesOverlayPushedBar {
            zelefinPushedChrome(title: title, trailing: trailing)
        } else {
            navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                #if !os(tvOS)
                .toolbarColorScheme(.dark, for: .navigationBar)
                #endif
                .toolbar {
                    if Trailing.self != EmptyView.self {
                        ToolbarItem(placement: .primaryAction) {
                            trailing()
                                .fixedSize()
                                .imageScale(.medium)
                                .controlSize(.regular)
                        }
                        .catalogToolbarHidesSystemBackground()
                    }
                }
        }
        #endif
    }

    @MainActor
    @ViewBuilder
    func catalogPushedChrome(
        title: String,
        filterCount: Int,
        sortTitle: String,
        showFilters: Binding<Bool>,
        showSort: Binding<Bool>
    ) -> some View {
        let chrome = catalogPushedChrome(title: title) {
            CatalogFilterSortButtons(
                filterCount: filterCount,
                sortTitle: sortTitle,
                onSort: { showSort.wrappedValue = true },
                onFilter: { showFilters.wrappedValue = true }
            )
        }
        #if os(tvOS)
        chrome.tvDockAccessory(filterCount: filterCount, sortTitle: sortTitle) { showFilters.wrappedValue = true }
        #else
        chrome
        #endif
    }
}

extension ToolbarContent {
    @ToolbarContentBuilder
    func catalogToolbarHidesSystemBackground() -> some ToolbarContent {
        #if !os(tvOS)
        if #available(iOS 26, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

struct CatalogFilterSheet: View {
    @Binding var query: CatalogBrowseQuery
    var options: CatalogFilterOptions
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session

    var body: some View {
        #if os(tvOS)
        phoneBody
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.zelefinPage.ignoresSafeArea())
        #else
        phoneBody
        #endif
    }

    private var phoneBody: some View {
        NavigationStack {
            List {
                section("Filters", CatalogStatusFilter.allCases, selection: $query.statuses) { $0.title }
                // Silo's Jellyfin-compatible API ignores feature, video type, tag, and studio filters.
                if !session.isSiloServer {
                    section("Features", CatalogFeatureFilter.allCases, selection: $query.features) { $0.title }
                }
                if !session.isSiloServer {
                    section("Video Type", CatalogVideoKind.allCases, selection: $query.videoKinds) { $0.title }
                }

                choiceLink("Genres", choices: options.genres, selected: $query.genres)
                choiceLink("Parental Ratings", choices: options.officialRatings, selected: $query.officialRatings)
                if !session.isSiloServer {
                    choiceLink("Tags", choices: options.tags, selected: $query.tags)
                }
                yearLink()
                if !session.isSiloServer {
                    choiceLink("Studios", choices: options.studios, selected: $query.studios)
                }
                choiceLink("Audio Languages", choices: options.languages, selected: $query.audioLanguages)
                choiceLink("Subtitle Languages", choices: options.languages, selected: $query.subtitleLanguages)
            }
            // Same grouped sections and checkmark rows as iPhone; on Apple TV the list style is `.grouped`.
            .catalogListChrome(title: AppLanguage.string("settings.filters", default: "Filters"), systemImage: "line.3.horizontal.decrease.circle.fill")
            #if !os(tvOS)
            .toolbarColorScheme(.dark, for: .navigationBar)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLanguage.string("common.clear", default: "Clear")) { query.clearFilters() }
                        .disabled(query.activeFilterCount == 0)
                }
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func section<Value: Hashable>(
        _ title: String,
        _ values: [Value],
        selection: Binding<Set<Value>>,
        name: @escaping (Value) -> String
    ) -> some View {
        Section(title) {
            ForEach(values, id: \.self) { value in
                Button {
                    if selection.wrappedValue.contains(value) {
                        selection.wrappedValue.remove(value)
                    } else {
                        selection.wrappedValue.insert(value)
                    }
                } label: {
                    CatalogCheckRow(title: name(value), isSelected: selection.wrappedValue.contains(value))
                }
                .zelefinRowBackground()
            }
        }
    }

    private func choiceLink(_ title: String, choices: [CatalogFilterChoice], selected: Binding<Set<String>>) -> some View {
        Group {
            if !choices.isEmpty {
                Section {
                    NavigationLink {
                        CatalogChoiceList(title: title, choices: choices, selected: selected)
                    } label: {
                        LabeledContent(title, value: summary(selected.wrappedValue, from: choices))
                    }
                    .zelefinRowBackground()
                }
            }
        }
    }

    private func yearLink() -> some View {
        Group {
            if !options.years.isEmpty {
                Section {
                    NavigationLink {
                        CatalogChoiceList(
                            title: AppLanguage.string("ui.years", default: "Years"),
                            choices: options.years,
                            selected: Binding(
                                get: { Set(query.years.map(String.init)) },
                                set: { query.years = Set($0.compactMap(Int.init)) }
                            )
                        )
                    } label: {
                        LabeledContent("Years", value: yearSummary)
                    }
                    .zelefinRowBackground()
                }
            }
        }
    }

    private func summary(_ selected: Set<String>, from choices: [CatalogFilterChoice]) -> String {
        guard !selected.isEmpty else { return "Any" }
        let names = choices.filter { selected.contains($0.id) }.map(\.name)
        if names.count <= 2 { return names.joined(separator: ", ") }
        return "\(names.count) selected"
    }

    private var yearSummary: String {
        guard !query.years.isEmpty else { return "Any" }
        let years = query.years.sorted(by: >).map(String.init)
        if years.count <= 2 { return years.joined(separator: ", ") }
        return "\(years.count) selected"
    }
}

struct CatalogChoiceList: View {
    let title: String
    let choices: [CatalogFilterChoice]
    @Binding var selected: Set<String>
    @State private var search = ""

    private var visible: [CatalogFilterChoice] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return choices }
        return choices.filter { $0.name.localizedCaseInsensitiveContains(term) }
    }

    var body: some View {
        List {
            Section {
                ForEach(visible) { choice in
                    Button {
                        if selected.contains(choice.id) {
                            selected.remove(choice.id)
                        } else {
                            selected.insert(choice.id)
                        }
                    } label: {
                        CatalogCheckRow(title: choice.name, isSelected: selected.contains(choice.id))
                    }
                    .zelefinRowBackground()
                }
            }
        }
        .catalogListChrome(title: title, systemImage: "line.3.horizontal.decrease.circle.fill")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(AppLanguage.string("common.clear", default: "Clear")) { selected = [] }
                    .disabled(selected.isEmpty)
            }
        }
    }
}

struct CatalogSortSheet: View {
    @Binding var query: CatalogBrowseQuery
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session

    private var sortFields: [CatalogSortField] {
        session.isSiloServer ? CatalogSortField.allCases.filter(\.isServedBySilo) : CatalogSortField.allCases
    }

    var body: some View {
        #if os(tvOS)
        phoneBody
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.zelefinPage.ignoresSafeArea())
        #else
        phoneBody
        #endif
    }

    private var phoneBody: some View {
        NavigationStack {
            List {
                Section(AppLanguage.string("ui.sort_by", default: "Sort By")) {
                    ForEach(sortFields) { field in
                        Button {
                            query.sort = field
                            if !field.allowsDirection {
                                query.sortAscending = true
                            }
                        } label: {
                            CatalogCheckRow(title: field.title, isSelected: query.sort == field)
                        }
                        .zelefinRowBackground()
                    }
                }
                if query.sort.allowsDirection {
                    Section(AppLanguage.string("ui.order", default: "Order")) {
                        sortOrderRow(title: AppLanguage.string("ui.ascending", default: "Ascending"), ascending: true)
                        sortOrderRow(title: AppLanguage.string("ui.descending", default: "Descending"), ascending: false)
                    }
                }
            }
            // Same grouped sections and checkmark rows as iPhone; on Apple TV the list style is `.grouped`.
            .catalogListChrome(title: AppLanguage.string("settings.sort", default: "Sort"), systemImage: "arrow.up.arrow.down.circle.fill")
            #if !os(tvOS)
            .toolbarColorScheme(.dark, for: .navigationBar)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func sortOrderRow(title: String, ascending: Bool) -> some View {
        Button {
            query.sortAscending = ascending
        } label: {
            CatalogCheckRow(title: title, isSelected: query.sortAscending == ascending)
        }
        .zelefinRowBackground()
    }
}


/// A selectable row: title left, checkmark right. Dark text while focused, because tvOS paints a
/// light platter behind the focused row and white text would vanish on it.
struct CatalogCheckRow: View {
    var title: String
    var isSelected: Bool
    @Environment(\.isFocused) private var isFocused

    private var ink: Color { isFocused ? .black : .white }

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(ink)
            Spacer()
            if isSelected {
                Image(systemName: "checkmark")
                    .foregroundStyle(isFocused ? ink : AccentPreferences.current)
                    .fontWeight(.semibold)
            }
        }
    }
}


private extension View {
    /// The Settings and Arrange look on iPhone, iPad and Mac: the same grouped list, canvas and rows. Apple TV keeps its own.
    @ViewBuilder
    func catalogListChrome(title: String, systemImage: String) -> some View {
        #if os(tvOS)
        self
            .zelefinInsetGroupedList()
            .zelefinHiddenScrollBackground()
            .background(Color.zelefinPage.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        #else
        self.zelefinSettingsChrome(title: title, systemImage: systemImage)
        #endif
    }
}
