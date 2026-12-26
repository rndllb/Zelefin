import SwiftUI

/// Text sizes for the sheets a title's More menu opens. The Mac's text styles run about four points
/// under the phone's, which reads small at desk distance, so the Mac steps each one up.
enum TitleSheetFont {
    #if targetEnvironment(macCatalyst)
    static let row: Font = .title3
    static let detail: Font = .body
    static let note: Font = .callout
    #else
    static let row: Font = .body
    static let detail: Font = .subheadline
    static let note: Font = .footnote
    #endif
}

enum TitleSheetMetrics {
    #if targetEnvironment(macCatalyst)
    static let thumbnail = CGSize(width: 80, height: 120)
    #else
    static let thumbnail = CGSize(width: 52, height: 78)
    #endif
}

/// A sheet opened from a title's More menu: Settings' accent canvas and raised rows, an X to close,
/// and on the Mac a page sized for a computer window instead of a phone.
struct TitleSheet<Content: View>: View {
    let title: String
    var closeDisabled: Bool
    var confirmTitle: String?
    var confirmDisabled: Bool
    var onConfirm: (() -> Void)?
    var onClose: () -> Void
    let content: Content

    init(
        title: String,
        closeDisabled: Bool = false,
        confirmTitle: String? = nil,
        confirmDisabled: Bool = false,
        onConfirm: (() -> Void)? = nil,
        onClose: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.closeDisabled = closeDisabled
        self.confirmTitle = confirmTitle
        self.confirmDisabled = confirmDisabled
        self.onConfirm = onConfirm
        self.onClose = onClose
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            content
                .font(TitleSheetFont.row)
                .zelefinSettingsChrome(title: title)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        CloseButton(action: onClose)
                            .disabled(closeDisabled)
                    }
                    if let confirmTitle, let onConfirm {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(confirmTitle, action: onConfirm)
                                .disabled(confirmDisabled)
                        }
                    }
                }
        }
        .zelefinTitleSheetSize()
    }
}

/// One row of a `TitleSheet` list: a title, an optional line under it, and optional artwork.
struct TitleSheetRow: View {
    let title: String
    var detail: String? = nil
    var detailLines = 3
    var imageURL: URL? = nil
    var showsImage = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if showsImage {
                PosterImage(url: imageURL)
                    .frame(width: TitleSheetMetrics.thumbnail.width, height: TitleSheetMetrics.thumbnail.height)
                    .posterCard(cornerRadius: PosterMetrics.thumbCornerRadius)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(TitleSheetFont.row.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(TitleSheetFont.detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(detailLines)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// A labeled text field for a `TitleSheet` form, with the label above so long values have room.
struct TitleSheetField: View {
    let label: String
    @Binding var text: String
    var prompt: String = ""
    var multiline = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(TitleSheetFont.note.weight(.semibold))
                .foregroundStyle(.secondary)
            if multiline {
                TextField(prompt, text: $text, axis: .vertical)
                    .lineLimit(5...14)
            } else {
                TextField(prompt, text: $text)
            }
        }
        .font(TitleSheetFont.row)
        .textFieldStyle(.plain)
        .padding(.vertical, 4)
    }
}

extension View {
    /// Hands a sheet the window's session and downloads again. On the Mac a sheet doesn't always inherit
    /// them, and a view inside that reads one crashes. Apply it where the sheet is presented.
    func zelefinSheetStores(_ session: SessionStore, _ downloads: DownloadStore) -> some View {
        environment(session).environment(downloads)
    }

    /// On the Mac, opens the sheet at a size meant for a computer window. Elsewhere it changes nothing.
    @ViewBuilder
    func zelefinTitleSheetSize() -> some View {
        #if targetEnvironment(macCatalyst)
        frame(minWidth: 640, idealWidth: 760, minHeight: 560, idealHeight: 760)
            .presentationSizing(.fitted)
        #else
        self
        #endif
    }
}

extension View {
    /// A page opened from a title: full screen on Apple TV, a sheet everywhere else.
    @ViewBuilder
    func zelefinTitlePage<Page: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder page: @escaping () -> Page
    ) -> some View {
        #if os(tvOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss, content: page)
        #else
        sheet(isPresented: isPresented, onDismiss: onDismiss, content: page)
        #endif
    }
}

extension View {
    @ViewBuilder
    func zelefinTitlePage<Value: Identifiable, Page: View>(
        item: Binding<Value?>,
        @ViewBuilder page: @escaping (Value) -> Page
    ) -> some View {
        #if os(tvOS)
        fullScreenCover(item: item, content: page)
        #else
        sheet(item: item, content: page)
        #endif
    }
}

#if os(tvOS)
/// The Apple TV shape of those pages: the title's artwork, the page name, and Close on the left,
/// and the page itself scrolling on the right. Back closes it unless it is busy.
struct TVTitlePage<Actions: View, Content: View>: View {
    let title: String
    let item: MediaItem
    var busy = false
    var onClose: () -> Void
    @ViewBuilder var actions: Actions
    @ViewBuilder var content: Content

    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSurfaces) private var surfaces
    /// Watched so the page recolors once the poster's color is known.
    @AppStorage(AccentPreferences.artworkHexKey) private var artworkHex = ""

    var body: some View {
        let _ = artworkHex
        HStack(alignment: .top, spacing: 70) {
            panel
                .frame(width: 440)
                .focusSection()
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 40)
            }
            .scrollClipDisabled()
            .focusSection()
        }
        .padding(.horizontal, 80)
        .padding(.top, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { backdrop }
        .tint(AccentPreferences.current)
        .environment(\.zelefinSurfaces, ZelefinSurfaces(accentHex: AccentPreferences.currentHex))
        .environment(\.zelefinArtworkLocked, true)
        .modifier(TVArtworkSource(url: posterURL))
        .task { await followPoster() }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(busy)
        .onExitCommand { if !busy { onClose() } }
    }

    private var posterURL: URL? {
        session.library?.artworkURL(for: item, style: .portrait)
    }

    private func followPoster() async {
        guard let url = posterURL, let image = await ArtworkCache.shared.load(from: url), !Task.isCancelled else { return }
        AccentPreferences.follow(ArtworkColor.hex(of: image, url: url))
    }

    private var backdrop: some View {
        ZStack {
            surfaces.canvas
            RadialGradient(
                colors: [AccentPreferences.current.opacity(0.28), .clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 1200
            )
        }
        .ignoresSafeArea()
    }

    private var panel: some View {
        let wide = item.kind == .episode
        return VStack(alignment: .leading, spacing: 24) {
            PosterImage(
                url: session.library?.artworkURL(for: item, style: wide ? .replayLandscape : .portrait),
                aspectRatio: wide ? 16 / 9 : 2 / 3
            )
            .frame(width: wide ? 440 : 300, height: wide ? 248 : 450)
            .clipShape(PosterMetrics.shape)
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 54, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(item.name)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
            }
            VStack(alignment: .leading, spacing: 16) {
                actions
                Button(action: onClose) {
                    Label(AppLanguage.string("common.close", default: "Close"), systemImage: "xmark")
                }
                .buttonStyle(TVPageChipStyle())
                .disabled(busy)
            }
            .focusEffectDisabled()
        }
        .padding(.top, 20)
    }
}

extension TVTitlePage where Actions == EmptyView {
    init(
        title: String,
        item: MediaItem,
        busy: Bool = false,
        onClose: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title: title, item: item, busy: busy, onClose: onClose, actions: { EmptyView() }, content: content)
    }
}

/// A heading over a group of rows, with an optional note under them.
struct TVPageSection<Content: View>: View {
    var title: String?
    var note: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                Text(title)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
            }
            content
            if let note {
                Text(note)
                    .font(.system(size: 22))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .focusSection()
    }
}

/// A full-width row, filled and outlined like the other accent buttons when focused.
struct TVPageRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(TVPageCard())
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct TVPageCard: ViewModifier {
    /// Set by a card that tracks its own focus; a button's label reads it from the environment.
    var focused: Bool?
    @Environment(\.isFocused) private var environmentFocused
    @Environment(\.isEnabled) private var isEnabled

    private var isFocused: Bool { focused ?? environmentFocused }

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .padding(.horizontal, 30)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            .background(PosterMetrics.shape.fill(AccentPreferences.current.opacity(isFocused ? 0.45 : 0.10)))
            .overlay(PosterMetrics.shape.strokeBorder(AccentPreferences.current.opacity(isFocused ? 0.9 : 0.22), lineWidth: 2))
            .scaleEffect(isFocused ? 1.02 : 1)
            .opacity(isEnabled ? 1 : 0.5)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// A card of text that only takes focus so the remote can scroll to it.
struct TVPageReadingCard: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .modifier(TVPageCard(focused: focused))
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
    }
}

/// A short pill for a choice or a single action; a chosen one stays filled.
struct TVPageChipStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        TVPageChip(configuration: configuration, selected: selected)
    }

    private struct TVPageChip: View {
        let configuration: ButtonStyle.Configuration
        let selected: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 26, weight: .semibold))
                .padding(.horizontal, 32)
                .frame(height: 66)
                .modifier(TVAccentPill(washed: !selected))
                .background { if selected { Capsule().fill(AccentPreferences.current.opacity(0.35)) } }
                .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
        }
    }
}

/// The inside of a row: optional artwork or symbol, a title, a line under it, and a trailing mark.
struct TVPageRowLabel: View {
    let title: String
    var detail: String?
    var symbol: String?
    var imageURL: URL?
    var showsImage = false
    var checked = false
    var busy = false

    var body: some View {
        HStack(spacing: 24) {
            if showsImage {
                PosterImage(url: imageURL)
                    .frame(width: 100, height: 150)
                    .clipShape(PosterMetrics.thumbShape)
            } else if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 34))
                    .frame(width: 52)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 30, weight: .semibold))
                    .multilineTextAlignment(.leading)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
            if busy {
                ProgressView()
            } else if checked {
                Image(systemName: "checkmark")
                    .font(.system(size: 30, weight: .bold))
            }
        }
    }
}

/// Loading, empty, or error text.
struct TVPageMessage: View {
    let text: String
    var loading = false
    var isError = false

    var body: some View {
        Group {
            if loading {
                SkeletonList(rows: 4)
                    .accessibilityLabel(text)
            } else {
                Text(text)
                    .font(.system(size: 28))
                    .foregroundStyle(isError ? Color.red : Color.white.opacity(0.65))
            }
        }
        .padding(.vertical, 12)
    }
}
#endif
