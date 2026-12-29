import SwiftUI

struct TitleEnhancedExtras: View {
    let item: MediaItem
    @Environment(SessionStore.self) private var session
    @State private var reviews: [JellyfinEnhancedReview] = []
    @State private var tmdbReviews: [TMDBUserReview] = []
    @State private var awards: JellyfinEnhancedAwards?
    @State private var showsEditor = false
    @State private var errorMessage: String?

    var body: some View {
        if session.jellyfinEnhancedAvailable, JellyfinEnhancedReviewKey.target(for: item) != nil {
            VStack(alignment: .leading, spacing: TitleDetailBottomLayout.sectionGap) {
                if let awards, !awards.isEmpty {
                    TitleAwardsSection(awards: awards)
                }
                if !tmdbReviews.isEmpty {
                    TitleTMDBReviewsSection(reviews: tmdbReviews)
                }
                TitleReviewsSection(
                    currentUserID: session.session?.userID ?? "",
                    isAdministrator: session.isAdministrator,
                    reviews: reviews,
                    onWrite: { showsEditor = true },
                    onDelete: { review in
                        Task { await delete(review) }
                    }
                )
            }
            .padding(.bottom, 20)
            #if os(tvOS)
            .focusSection()
            #endif
            .task(id: "\(item.id)-\(item.tmdbID ?? 0)") { await refresh() }
            .zelefinTitlePage(isPresented: $showsEditor) {
                TitleReviewEditor(
                    existing: reviews.first { $0.isAuthored(by: session.session?.userID ?? "") },
                    onSave: { content, rating in
                        Task { await save(content: content, rating: rating) }
                    },
                    onDelete: {
                        if let mine = reviews.first(where: { $0.isAuthored(by: session.session?.userID ?? "") }) {
                            Task { await delete(mine) }
                        }
                    },
                    onClose: { showsEditor = false }
                )
            }
            .alert(AppLanguage.string("ui.reviews", default: "Reviews"), isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func refresh() async {
        guard let client = session.client,
              let target = JellyfinEnhancedReviewKey.target(for: item)
        else { return }
        let enhanced = JellyfinEnhancedClient(client: client)
        async let fetchedReviews = enhanced.reviews(mediaType: target.mediaType, tmdbID: target.tmdbID)
        async let fetchedTMDB = enhanced.tmdbReviews(mediaType: target.mediaType, tmdbID: target.tmdbID)
        async let fetchedAwards = enhanced.awards(mediaType: target.mediaType, tmdbID: target.tmdbID)
        reviews = (try? await fetchedReviews) ?? []
        tmdbReviews = await fetchedTMDB
        awards = await fetchedAwards
    }

    private func save(content: String, rating: Double?) async {
        guard let client = session.client,
              let target = JellyfinEnhancedReviewKey.target(for: item)
        else { return }
        do {
            try await JellyfinEnhancedClient(client: client).saveReview(
                mediaType: target.mediaType,
                tmdbID: target.tmdbID,
                content: content,
                rating: rating
            )
            showsEditor = false
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ review: JellyfinEnhancedReview) async {
        guard let client = session.client,
              let target = JellyfinEnhancedReviewKey.target(for: item)
        else { return }
        let enhanced = JellyfinEnhancedClient(client: client)
        do {
            if review.isAuthored(by: session.session?.userID ?? "") {
                try await enhanced.deleteOwnReview(mediaType: target.mediaType, tmdbID: target.tmdbID)
            } else {
                try await enhanced.deleteReview(
                    userID: review.userID,
                    mediaType: target.mediaType,
                    tmdbID: target.tmdbID
                )
            }
            showsEditor = false
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct TitleTMDBReviewsSection: View {
    let reviews: [TMDBUserReview]
    @State private var expanded = false
    @State private var expandedIDs: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: TitleDetailBottomLayout.rowGap) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expanded.toggle()
                    if !expanded {
                        expandedIDs = []
                    }
                }
            } label: {
                HStack(spacing: TitleDetailBottomLayout.headerIconGap) {
                    Image(systemName: "quote.opening")
                        .font(TitleDetailBottomLayout.headerIconFont)
                        .foregroundStyle(.white.opacity(0.72))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppLanguage.string("detail.tmdb_reviews", default: "TMDB Reviews"))
                            .font(TitleDetailBottomLayout.headerTitleFont)
                            .foregroundStyle(.white)
                        Text(summary)
                            .font(TitleDetailBottomLayout.headerSubtitleFont)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer(minLength: 8)
                    if let stars = TMDBUserReview.averageStars(in: reviews) {
                        TitleStarRating(rating: stars, size: TitleDetailBottomLayout.headerStarSize)
                    }
                    Image(systemName: "chevron.down")
                        .font(TitleDetailBottomLayout.chevronFont)
                        .foregroundStyle(.white.opacity(0.45))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.horizontal, TitleDetailBottomLayout.headerInnerInset)
                .padding(.vertical, TitleDetailBottomLayout.headerVerticalPadding)
                .modifier(TitleDetailFocusChrome())
                .contentShape(Rectangle())
            }
            .modifier(TitleDetailPlainFocusButton())
            .padding(.horizontal, TitleDetailBottomLayout.pageInset)
            .accessibilityLabel(headerAccessibility)
            .accessibilityHint(expanded ? AppLanguage.string("ui.collapse", default: "Collapse") : AppLanguage.string("ui.show_reviews", default: "Show reviews"))

            if expanded {
                VStack(alignment: .leading, spacing: TitleDetailBottomLayout.rowGap) {
                    ForEach(reviews) { review in
                        reviewRow(review)
                    }
                }
                .padding(.horizontal, TitleDetailBottomLayout.pageInset)
            }
        }
    }

    private var summary: String {
        reviews.count == 1 ? "1 review" : "\(reviews.count) reviews"
    }

    private var headerAccessibility: String {
        if let stars = TMDBUserReview.averageStars(in: reviews) {
            return "TMDB Reviews, \(summary), \(String(format: "%.1f", stars)) out of 5 stars"
        }
        return "TMDB Reviews, \(summary)"
    }

    private func reviewRow(_ review: TMDBUserReview) -> some View {
        let isOpen = expandedIDs.contains(review.id)
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                if isOpen {
                    expandedIDs.remove(review.id)
                } else {
                    expandedIDs.insert(review.id)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: TitleDetailBottomLayout.reviewInnerGap) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(review.author)
                        .font(TitleDetailBottomLayout.reviewAuthorFont)
                        .foregroundStyle(.white)
                    Spacer(minLength: 8)
                    if let stars = review.starsOutOfFive {
                        TitleStarRating(rating: stars, size: TitleDetailBottomLayout.reviewStarSize)
                    }
                }
                Text(review.content)
                    .font(TitleDetailBottomLayout.reviewBodyFont)
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(isOpen ? nil : TitleDetailBottomLayout.collapsedReviewLines)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(TitleDetailBottomLayout.reviewCardPadding)
            .modifier(TitleDetailFocusChrome())
            .contentShape(Rectangle())
        }
        .modifier(TitleDetailPlainFocusButton())
        .accessibilityHint(isOpen ? AppLanguage.string("ui.collapse_review", default: "Collapse review") : AppLanguage.string("ui.show_full_review", default: "Show full review"))
    }
}

struct TitleAwardsSection: View {
    let awards: JellyfinEnhancedAwards
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: TitleDetailBottomLayout.rowGap) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: TitleDetailBottomLayout.headerIconGap) {
                    Image(systemName: "trophy.fill")
                        .font(TitleDetailBottomLayout.headerIconFont)
                        .foregroundStyle(.white.opacity(0.72))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppLanguage.string("detail.awards", default: "Awards"))
                            .font(TitleDetailBottomLayout.headerTitleFont)
                            .foregroundStyle(.white)
                        Text(awards.summary)
                            .font(TitleDetailBottomLayout.headerSubtitleFont)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(TitleDetailBottomLayout.chevronFont)
                        .foregroundStyle(.white.opacity(0.45))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.horizontal, TitleDetailBottomLayout.headerInnerInset)
                .padding(.vertical, TitleDetailBottomLayout.headerVerticalPadding)
                .modifier(TitleDetailFocusChrome())
                .contentShape(Rectangle())
            }
            .modifier(TitleDetailPlainFocusButton())
            .padding(.horizontal, TitleDetailBottomLayout.pageInset)
            .accessibilityLabel("Awards, \(awards.summary)")
            .accessibilityHint(expanded ? AppLanguage.string("ui.collapse", default: "Collapse") : AppLanguage.string("ui.show_award_list", default: "Show award list"))

            if expanded {
                VStack(alignment: .leading, spacing: TitleDetailBottomLayout.awardGap) {
                    ForEach(awards.awards) { award in
                        tvFocusCard {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(award.name)
                                        .font(TitleDetailBottomLayout.awardTitleFont)
                                        .foregroundStyle(.white)
                                    Spacer(minLength: 8)
                                    Text(award.isWin ? AppLanguage.string("ui.won", default: "Won") : AppLanguage.string("ui.nominated", default: "Nominated"))
                                        .font(TitleDetailBottomLayout.headerSubtitleFont)
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                                HStack(spacing: 8) {
                                    if let year = award.year {
                                        Text(String(year))
                                            .font(TitleDetailBottomLayout.reviewBodyFont)
                                            .foregroundStyle(.white.opacity(0.48))
                                    }
                                    if let detail = award.detailLine {
                                        Text(detail)
                                            .font(TitleDetailBottomLayout.reviewBodyFont)
                                            .foregroundStyle(.white.opacity(0.48))
                                            .lineLimit(2)
                                    }
                                }
                            }
                            .padding(TitleDetailBottomLayout.reviewCardPadding)
                            .modifier(TitleDetailFocusChrome())
                        }
                    }
                }
                .padding(.horizontal, TitleDetailBottomLayout.pageInset)
            }
        }
    }
}

struct TitleReviewsSection: View {
    let currentUserID: String
    let isAdministrator: Bool
    let reviews: [JellyfinEnhancedReview]
    var onWrite: () -> Void
    var onDelete: (JellyfinEnhancedReview) -> Void

    private var mine: JellyfinEnhancedReview? {
        reviews.first { $0.isAuthored(by: currentUserID) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TitleDetailBottomLayout.rowGap) {
            SectionHeader(title: AppLanguage.string("ui.reviews", default: "Reviews"), showsChevron: false)

            HStack(spacing: 12) {
                if let average = JellyfinEnhancedReview.averageRating(in: reviews) {
                    TitleStarRating(rating: average, size: TitleDetailBottomLayout.summaryStarSize)
                    Text(String(format: "%.1f", average))
                        .font(TitleDetailBottomLayout.summaryValueFont)
                        .foregroundStyle(.white)
                    Text(reviews.count == 1 ? "1 rating" : "\(reviews.count) ratings")
                        .font(TitleDetailBottomLayout.summaryMetaFont)
                        .foregroundStyle(.white.opacity(0.48))
                } else if !reviews.isEmpty {
                    Text(reviews.count == 1 ? "1 review" : "\(reviews.count) reviews")
                        .font(TitleDetailBottomLayout.summaryMetaFont)
                        .foregroundStyle(.white.opacity(0.48))
                } else {
                    Text(AppLanguage.string("detail.no_reviews", default: "No reviews yet"))
                        .font(TitleDetailBottomLayout.summaryMetaFont)
                        .foregroundStyle(.white.opacity(0.48))
                }
                Spacer(minLength: 8)
                writeReviewButton
            }
            .padding(.horizontal, TitleDetailBottomLayout.pageInset)

            if !reviews.isEmpty {
                VStack(alignment: .leading, spacing: TitleDetailBottomLayout.reviewListGap) {
                    ForEach(reviews) { review in
                        reviewRow(review)
                    }
                }
                .padding(.horizontal, TitleDetailBottomLayout.pageInset)
            }
        }
    }

    @ViewBuilder
    private var writeReviewButton: some View {
        Button(action: onWrite) {
            Text(mine == nil ? AppLanguage.string("ui.write_a_review", default: "Write a Review") : AppLanguage.string("ui.edit_your_review", default: "Edit Your Review"))
                #if os(tvOS)
                .font(.system(size: 22, weight: .semibold))
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
                .modifier(TVAccentPill())
                #else
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                #endif
        }
        #if os(tvOS)
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        #endif
    }

    private func reviewRow(_ review: JellyfinEnhancedReview) -> some View {
        VStack(alignment: .leading, spacing: TitleDetailBottomLayout.reviewInnerGap) {
            tvFocusCard {
                VStack(alignment: .leading, spacing: TitleDetailBottomLayout.reviewInnerGap) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(review.userName)
                            .font(TitleDetailBottomLayout.reviewAuthorFont)
                            .foregroundStyle(.white)
                        Spacer(minLength: 8)
                        if let rating = review.rating {
                            TitleStarRating(rating: rating, size: TitleDetailBottomLayout.reviewStarSize)
                        }
                    }
                    if review.hasText {
                        Text(review.content)
                            .font(TitleDetailBottomLayout.libraryReviewBodyFont)
                            .foregroundStyle(.white.opacity(0.86))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(TitleDetailBottomLayout.reviewCardPadding)
                .modifier(TitleDetailFocusChrome())
            }

            if review.isAuthored(by: currentUserID) || isAdministrator {
                Button(AppLanguage.string("common.delete", default: "Delete"), role: .destructive) {
                    onDelete(review)
                }
                #if os(tvOS)
                .font(.system(size: 22, weight: .semibold))
                .buttonStyle(TVPlainButtonStyle())
                .focusEffectDisabled()
                #else
                .font(.footnote.weight(.semibold))
                #endif
            }
        }
    }
}

struct TitleStarRating: View {
    let rating: Double
    var size: CGFloat = 16

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { star in
                Image(systemName: glyph(for: star))
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .accessibilityLabel("\(rating, specifier: "%.1f") out of 5 stars")
    }

    private func glyph(for star: Int) -> String {
        let filled = rating + 0.001
        if filled >= Double(star) { return "star.fill" }
        if filled >= Double(star) - 0.5 { return "star.leadinghalf.filled" }
        return "star"
    }
}

struct TitleReviewEditor: View {
    var existing: JellyfinEnhancedReview?
    var onSave: (String, Double?) -> Void
    var onDelete: (() -> Void)?
    var onClose: () -> Void

    @State private var content: String
    @State private var rating: Double?

    init(
        existing: JellyfinEnhancedReview?,
        onSave: @escaping (String, Double?) -> Void,
        onDelete: (() -> Void)?,
        onClose: @escaping () -> Void
    ) {
        self.existing = existing
        self.onSave = onSave
        self.onDelete = onDelete
        self.onClose = onClose
        _content = State(initialValue: existing?.content ?? "")
        _rating = State(initialValue: existing?.rating)
    }

    var body: some View {
        TitleSheet(
            title: existing == nil ? AppLanguage.string("ui.write_a_review", default: "Write a Review") : AppLanguage.string("ui.edit_review", default: "Edit Review"),
            confirmTitle: "Save",
            confirmDisabled: !JellyfinEnhancedReviewPayload.isValid(content: content, rating: rating),
            onConfirm: { onSave(content, rating) },
            onClose: onClose
        ) {
            List {
                Section(AppLanguage.string("ui.rating", default: "Rating")) {
                    HStack {
                        ForEach(1...5, id: \.self) { star in
                            Button {
                                tapStar(star)
                            } label: {
                                Image(systemName: glyph(for: star))
                                    .font(.title3)
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(star) stars")
                        }
                        Spacer()
                        if let rating {
                            Text(rating.truncatingRemainder(dividingBy: 1) == 0
                                 ? "\(Int(rating))"
                                 : String(format: "%.1f", rating))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .zelefinRowBackground()
                Section(AppLanguage.string("ui.review", default: "Review")) {
                    TextField(AppLanguage.string("ui.what_did_you_think", default: "What did you think?"), text: $content, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(4...12)
                }
                .zelefinRowBackground()
                if existing != nil, onDelete != nil {
                    Section {
                        Button(AppLanguage.string("ui.delete_review", default: "Delete Review"), role: .destructive) {
                            onDelete?()
                        }
                    }
                    .zelefinRowBackground()
                }
            }
        }
    }

    private func tapStar(_ star: Int) {
        let value = Double(star)
        if rating == value, star > 1 {
            rating = value - 0.5
        } else {
            rating = value
        }
    }

    private func glyph(for star: Int) -> String {
        guard let rating else { return "star" }
        if rating + 0.001 >= Double(star) { return "star.fill" }
        if rating + 0.001 >= Double(star) - 0.5 { return "star.leadinghalf.filled" }
        return "star"
    }
}

/// Phone keeps the compact title-page metrics; Apple TV uses the same larger type and insets as the rest of the 10-foot layout.
enum TitleDetailBottomLayout {
    static var pageInset: CGFloat { DetailRowLayout.inset }

    static var sectionGap: CGFloat {
        #if os(tvOS)
        28
        #else
        20
        #endif
    }

    static var rowGap: CGFloat {
        #if os(tvOS)
        18
        #else
        12
        #endif
    }

    static var headerIconGap: CGFloat {
        #if os(tvOS)
        14
        #else
        8
        #endif
    }

    static var headerInnerInset: CGFloat {
        #if os(tvOS)
        28
        #else
        0
        #endif
    }

    static var headerVerticalPadding: CGFloat {
        #if os(tvOS)
        18
        #else
        0
        #endif
    }

    static var headerTitleFont: Font {
        #if os(tvOS)
        .system(size: 28, weight: .semibold)
        #else
        .title3.weight(.semibold)
        #endif
    }

    static var headerSubtitleFont: Font {
        #if os(tvOS)
        .system(size: 20, weight: .semibold)
        #else
        .caption.weight(.semibold)
        #endif
    }

    static var headerIconFont: Font {
        #if os(tvOS)
        .system(size: 24, weight: .semibold)
        #else
        .footnote.weight(.semibold)
        #endif
    }

    static var chevronFont: Font {
        #if os(tvOS)
        .system(size: 22, weight: .bold)
        #else
        .footnote.weight(.bold)
        #endif
    }

    static var headerStarSize: CGFloat {
        #if os(tvOS)
        20
        #else
        12
        #endif
    }

    static var reviewAuthorFont: Font {
        #if os(tvOS)
        .system(size: 26, weight: .semibold)
        #else
        .subheadline.weight(.semibold)
        #endif
    }

    static var reviewBodyFont: Font {
        #if os(tvOS)
        .system(size: 24)
        #else
        .footnote
        #endif
    }

    static var libraryReviewBodyFont: Font {
        #if os(tvOS)
        .system(size: 24)
        #else
        .body
        #endif
    }

    static var reviewStarSize: CGFloat {
        #if os(tvOS)
        20
        #else
        11
        #endif
    }

    static var collapsedReviewLines: Int {
        #if os(tvOS)
        3
        #else
        2
        #endif
    }

    static var reviewInnerGap: CGFloat {
        #if os(tvOS)
        10
        #else
        4
        #endif
    }

    static var reviewCardPadding: CGFloat {
        #if os(tvOS)
        24
        #else
        0
        #endif
    }

    static var reviewListGap: CGFloat {
        #if os(tvOS)
        20
        #else
        16
        #endif
    }

    static var awardGap: CGFloat {
        #if os(tvOS)
        18
        #else
        14
        #endif
    }

    static var awardTitleFont: Font {
        #if os(tvOS)
        .system(size: 26)
        #else
        .body
        #endif
    }

    static var summaryStarSize: CGFloat {
        #if os(tvOS)
        22
        #else
        14
        #endif
    }

    static var summaryValueFont: Font {
        #if os(tvOS)
        .system(size: 26, weight: .semibold)
        #else
        .body.weight(.semibold)
        #endif
    }

    static var summaryMetaFont: Font {
        #if os(tvOS)
        .system(size: 22)
        #else
        .footnote
        #endif
    }
}

private struct TitleDetailFocusChrome: ViewModifier {
    func body(content: Content) -> some View {
        #if os(tvOS)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .zelefinLiquidGlassCard(cornerRadius: PosterMetrics.cornerRadius)
            .modifier(TVLoginFocus(cornerRadius: PosterMetrics.cornerRadius))
        #else
        content
        #endif
    }
}

@ViewBuilder
private func tvFocusCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    #if os(tvOS)
    Button(action: {}) {
        content()
    }
    .buttonStyle(TVPlainButtonStyle())
    .focusEffectDisabled()
    #else
    content()
    #endif
}

private struct TitleDetailPlainFocusButton: ViewModifier {
    func body(content: Content) -> some View {
        #if os(tvOS)
        content
            .buttonStyle(TVPlainButtonStyle())
            .focusEffectDisabled()
        #else
        content
            .buttonStyle(.plain)
        #endif
    }
}
