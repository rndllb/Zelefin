import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum CatalogAlphabetIndex {
    /// Jellyfin sorts by a name with a leading "The", "A" or "An" removed, so the letter has to match
    /// or titles like "The Addams Family" land in a T group among the A's.
    private static func sortKey(_ text: String) -> Substring {
        var rest = Substring(text)
        while let first = rest.first, first.isWhitespace { rest = rest.dropFirst() }
        // Cheap prefix test: this runs for every title on every layout pass, so no lowercased copies.
        for article in ["the ", "an ", "a "] where rest.count > article.count
            && rest.prefix(article.count).caseInsensitiveCompare(article) == .orderedSame {
            var tail = rest.dropFirst(article.count)
            while let first = tail.first, first.isWhitespace { tail = tail.dropFirst() }
            if !tail.isEmpty { return tail }
        }
        return rest
    }

    static func sectionLetter(for text: String) -> Character {
        let trimmed = sortKey(text)
        guard let first = trimmed.first else { return "#" }
        if first.isNumber { return "#" }
        guard first.isLetter else { return "#" }
        // Plain A–Z is nearly every title: no locale-aware folding needed.
        if first.isASCII {
            let upper = Character(first.uppercased())
            return upper.isASCII && upper.isLetter ? upper : "#"
        }
        let folded = String(first)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        guard let foldedFirst = folded.uppercased().first else { return "#" }
        if let scalar = foldedFirst.unicodeScalars.first, scalar.isASCII, (65...90).contains(scalar.value) {
            return foldedFirst
        }
        return "#"
    }

    static func letters(in items: [MediaItem]) -> [Character] {
        var seen = Set<Character>()
        for item in items {
            seen.insert(sectionLetter(for: item.name))
        }
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return alphabet.filter(seen.contains) + (seen.contains("#") ? ["#"] : [])
    }

    static func headerID(for letter: Character) -> String { "letter-header-\(letter)" }

    /// Consecutive runs of titles that share a starting letter, in display order, so a descending
    /// sort still groups correctly.
    static func sections(of items: [MediaItem]) -> [(letter: Character, items: [MediaItem])] {
        var result: [(letter: Character, items: [MediaItem])] = []
        for item in items {
            let letter = sectionLetter(for: item.name)
            if let last = result.last, last.letter == letter {
                result[result.count - 1].items.append(item)
            } else {
                result.append((letter, [item]))
            }
        }
        return result
    }

    /// `sections(of:)` with the numbered group last. The server puts it first when ascending, so it is
    /// shown after Z, matching where "#" sits in the letter column.
    static func displaySections(of items: [MediaItem]) -> [(letter: Character, items: [MediaItem])] {
        var result = sections(of: items)
        if result.count > 1, result.first?.letter == "#", result.last?.letter != "#" {
            result.append(result.removeFirst())
        }
        return result
    }

    static func firstItemID(for letter: Character, in items: [MediaItem]) -> String? {
        items.first { sectionLetter(for: $0.name) == letter }?.id
    }
}

extension Array where Element == MediaItem {
    func catalogLetterIndex() -> [Character: Int] {
        var map: [Character: Int] = [:]
        enumerated().forEach { position, item in
            let letter = CatalogAlphabetIndex.sectionLetter(for: item.name)
            if map[letter] == nil {
                map[letter] = position
            }
        }
        return map
    }
}

/// Trailing A–Z scrubber matching Vellum Music: drag the strip, jump instantly, stay pinned.
struct CatalogAlphabetRail: View {
    let items: [MediaItem]
    /// True when the grid shows a letter header above each group (Apple TV, sorted by name).
    var sectioned = false
    let scrollTo: (String) -> Void

    private let hitWidth: CGFloat = 40
    private let letterWidth: CGFloat = 18
    private let rowHeight: CGFloat = 14
    private let rowSpacing: CGFloat = 1
    private let trailingMargin: CGFloat = -1
    private let navBarHeight: CGFloat = 44

    @State private var selectedLetter: Character?
    @State private var lastReportedLetter: Character?

    private let deviceTopInset: CGFloat
    private let deviceBottomInset: CGFloat

    private let letters: [Character]

    init(items: [MediaItem], sectioned: Bool = false, scrollTo: @escaping (String) -> Void) {
        self.items = items
        self.letters = CatalogAlphabetIndex.letters(in: items)
        self.sectioned = sectioned
        self.scrollTo = scrollTo
        #if os(iOS)
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first
        let window = scene?.keyWindow ?? scene?.windows.first
        self.deviceTopInset = window?.safeAreaInsets.top ?? 0
        self.deviceBottomInset = window?.safeAreaInsets.bottom ?? 0
        #else
        self.deviceTopInset = 0
        self.deviceBottomInset = 0
        #endif
    }

    var body: some View {
        #if os(tvOS)
        TVLetterColumn(items: items, sectioned: sectioned, scrollTo: scrollTo)
        #else
        scrubber
        #endif
    }

    private var scrubber: some View {
        let letters = letters
        return GeometryReader { geo in
            let contentTop = deviceTopInset + navBarHeight
            let contentBottom = geo.size.height - deviceBottomInset
            let contentCenterY = (contentTop + contentBottom) / 2
            let trailingX = geo.size.width - trailingMargin - letterWidth / 2
            let stackHeight = Self.stackHeight(
                count: letters.count,
                rowHeight: rowHeight,
                rowSpacing: rowSpacing
            )
            let stackOriginGlobalY = geo.frame(in: .global).minY + contentCenterY - stackHeight / 2

            VStack(spacing: rowSpacing) {
                ForEach(letters, id: \.self) { letter in
                    Text(String(letter))
                        .font(.system(size: 11, weight: selectedLetter == letter ? .bold : .semibold))
                        .foregroundStyle(
                            selectedLetter == letter
                                ? AccentPreferences.current
                                : AccentPreferences.current.opacity(0.88)
                        )
                        .frame(width: letterWidth, height: rowHeight)
                }
            }
            .frame(width: hitWidth)
            .contentShape(Rectangle())
            #if !os(tvOS)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { value in
                        guard let index = Self.letterIndex(
                            atGlobalY: value.location.y,
                            stackOriginGlobalY: stackOriginGlobalY,
                            count: letters.count,
                            rowHeight: rowHeight,
                            rowSpacing: rowSpacing
                        ),
                        letters.indices.contains(index) else { return }
                        select(letters[index])
                    }
                    .onEnded { _ in
                        lastReportedLetter = nil
                        selectedLetter = nil
                    }
            )
            #endif
            .position(x: trailingX, y: contentCenterY)
        }
        .ignoresSafeArea()
        .allowsHitTesting(!letters.isEmpty)
        .transaction { $0.animation = nil }
        .animation(nil, value: selectedLetter)
    }

    private func select(_ letter: Character) {
        guard lastReportedLetter != letter else { return }
        lastReportedLetter = letter
        selectedLetter = letter
        #if canImport(UIKit)
        #if !os(tvOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
        #endif
        if let id = CatalogAlphabetIndex.firstItemID(for: letter, in: items) {
            scrollTo(id)
        }
    }

    private static func stackHeight(count: Int, rowHeight: CGFloat, rowSpacing: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        return CGFloat(count) * rowHeight + CGFloat(max(0, count - 1)) * rowSpacing
    }

    private static func letterIndex(
        atGlobalY globalY: CGFloat,
        stackOriginGlobalY: CGFloat,
        count: Int,
        rowHeight: CGFloat,
        rowSpacing: CGFloat
    ) -> Int? {
        guard count > 0 else { return nil }
        let height = stackHeight(count: count, rowHeight: rowHeight, rowSpacing: rowSpacing)
        guard height > 0 else { return nil }
        let relativeY = globalY - stackOriginGlobalY
        guard relativeY >= 0, relativeY < height else { return nil }
        return min(count - 1, max(0, Int(relativeY / (rowHeight + rowSpacing))))
    }
}

#if os(tvOS)
/// Apple TV's A–Z index: a column of letters down the right edge of the page. Push right from the
/// last poster in a row to reach it, move up and down to a letter, and press select to jump the grid
/// there. Focus stays on the column, so nothing drags the page back to the top.
private struct TVLetterColumn: View {
    let items: [MediaItem]
    var sectioned = false
    let scrollTo: (String) -> Void

    private var letters: [Character] { CatalogAlphabetIndex.letters(in: items) }

    var body: some View {
        // Letters only mean something when the grid is in name order (the headers use the same rule).
        if sectioned, letters.count > 1 {
            VStack(spacing: 2) {
                ForEach(letters, id: \.self) { letter in
                    TVLetterButton(letter: letter) {
                        if sectioned {
                            scrollTo(CatalogAlphabetIndex.headerID(for: letter))
                        } else if let id = CatalogAlphabetIndex.firstItemID(for: letter, in: items) {
                            scrollTo(id)
                        }
                    }
                }
            }
            // The focus area is only the strip of letters. It must be applied before the frame below
            // stretches the view over the whole page, or it swallows focus from every poster.
            .focusSection()
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .allowsHitTesting(true)
        }
    }
}

private struct TVLetterButton: View {
    let letter: Character
    let action: () -> Void

    var body: some View {
        Button(action: action) { Label(letter: letter) }
            .buttonStyle(TVPlainButtonStyle())
            .accessibilityLabel(String(letter))
    }

    private struct Label: View {
        let letter: Character
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            Text(String(letter))
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(isFocused ? Color.black : AccentPreferences.current)
                .frame(width: 48, height: 30)
                .background(Capsule(style: .continuous).fill(isFocused ? Color.white : Color.clear))
                .scaleEffect(isFocused ? 1.15 : 1)
        }
    }
}
#endif

/// The grid's items, with a letter header above each group on Apple TV when `sectioned` is on.
/// Everywhere else this is a plain `ForEach`.
struct LetterSectionedItems<Content: View>: View {
    let items: [MediaItem]
    var sectioned = false
    @ViewBuilder var content: (MediaItem) -> Content

    var body: some View {
        #if os(tvOS)
        if sectioned {
            let sections = CatalogAlphabetIndex.displaySections(of: items)
            ForEach(Array(sections.enumerated()), id: \.element.items[0].id) { index, section in
                Section {
                    ForEach(section.items) { content($0) }
                } header: {
                    // A letter that comes back later in the list gets no second header or id.
                    if !sections[..<index].contains(where: { $0.letter == section.letter }) {
                        TVLetterHeader(letter: section.letter)
                            .id(CatalogAlphabetIndex.headerID(for: section.letter))
                    }
                }
            }
        } else {
            ForEach(items) { content($0) }
        }
        #else
        ForEach(items) { content($0) }
        #endif
    }
}

#if os(tvOS)
private struct TVLetterHeader: View {
    let letter: Character

    var body: some View {
        HStack(spacing: 20) {
            Text(String(letter))
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(AccentPreferences.current)
            Rectangle()
                .fill(Color.white.opacity(0.14))
                .frame(height: 2)
        }
        .padding(.top, 28)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityAddTraits(.isHeader)
    }
}
#endif
