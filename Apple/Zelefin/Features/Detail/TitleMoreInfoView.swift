import SwiftUI

struct TitleMoreInfoView: View {
    let item: MediaItem
    let info: TitleMoreInfo
    var onClose: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        #if os(tvOS)
        TVTitlePage(title: AppLanguage.string("common.more_info", default: "More Info"), item: item, onClose: onClose) {
            VStack(alignment: .leading, spacing: 18) {
                if let overview = item.overview, !overview.isEmpty {
                    SpoilerOverview(item: item) {
                        Text(overview)
                            .font(.system(size: 28))
                    }
                }
                TitleSpecsRow(item: item)
                if let note = info.accessibilityNote {
                    Text(note)
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            .modifier(TVPageReadingCard())
            tvFacts(AppLanguage.string("detail.information", default: "Information"), info.information)
            tvFacts(AppLanguage.string("detail.languages", default: "Languages"), info.languages)
            tvFacts(AppLanguage.string("detail.file", default: "File"), info.file)
        }
        #else
        VStack(spacing: 0) {
            headerBar
            ScrollView(showsIndicators: true) {
                VStack(alignment: .leading, spacing: 28) {
                    if let overview = item.overview, !overview.isEmpty {
                        SpoilerOverview(item: item) {
                            Text(overview)
                                .font(.body)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    TitleSpecsRow(item: item)
                    if !info.information.isEmpty {
                        moreSection(title: AppLanguage.string("detail.information", default: "Information"), rows: info.information)
                    }
                    if !info.languages.isEmpty {
                        moreSection(title: AppLanguage.string("detail.languages", default: "Languages"), rows: info.languages)
                    }
                    if !info.file.isEmpty {
                        moreSection(title: AppLanguage.string("detail.file", default: "File"), rows: info.file)
                    }
                    if !info.links.isEmpty {
                        linksSection
                    }
                    if let note = info.accessibilityNote {
                        accessibilitySection(note)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(Self.sheetBackground.ignoresSafeArea())
        .preferredColorScheme(.dark)
        #endif
    }

    #if os(tvOS)
    /// Each fact is focusable so the remote can scroll the page. Links are left out: Apple TV has no browser.
    @ViewBuilder
    private func tvFacts(_ title: String, _ rows: [TitleMoreRow]) -> some View {
        if !rows.isEmpty {
            TVPageSection(title: title) {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(row.label)
                            .font(.system(size: 22))
                            .foregroundStyle(.white.opacity(0.55))
                        Text(row.value)
                            .font(.system(size: 28))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .modifier(TVPageReadingCard())
                }
            }
        }
    }
    #endif

    static let sheetBackground = Color(red: 32 / 255, green: 32 / 255, blue: 34 / 255)

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Color.clear
                .frame(width: 46, height: 46)

            VStack(spacing: 3) {
                Text(item.name)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                if let genre = item.genres.first, !genre.isEmpty {
                    Text(genre)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .frame(maxWidth: .infinity)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .zelefinLiquidGlassCircle()
            .accessibilityLabel(AppLanguage.string("common.close", default: "Close"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private func moreSection(title: String, rows: [TitleMoreRow]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(.white)
            TitleMoreRowsList(rows: rows)
        }
    }

    private var linksSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(AppLanguage.string("detail.links", default: "Links"))
                .font(.title2.bold())
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(info.links) { link in
                    Button {
                        openURL(link.url)
                    } label: {
                        Text(link.name)
                            .font(.body)
                            .foregroundStyle(.white)
                            .underline()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func accessibilitySection(_ note: String) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(AppLanguage.string("detail.accessibility", default: "Accessibility"))
                .font(.title2.bold())
                .foregroundStyle(.white)
            HStack(alignment: .top, spacing: 10) {
                Text(AppLanguage.string("detail.cc", default: "CC"))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .overlay {
                        PosterMetrics.tagShape
                            .strokeBorder(.white.opacity(0.85), lineWidth: 1)
                    }
                    .accessibilityHidden(true)
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.72))
            }
        }
    }
}

struct TitleFactsSection: View {
    let title: String
    let rows: [TitleMoreRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: title, showsChevron: false)
            TitleMoreRowsList(rows: rows)
                .padding(.horizontal, DetailRowLayout.inset)
        }
    }
}

struct TitleMoreRowsList: View {
    let rows: [TitleMoreRow]

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            ForEach(rows) { row in
                #if os(tvOS)
                Button(action: {}) {
                    factRow(row)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .zelefinLiquidGlassCard(cornerRadius: PosterMetrics.cornerRadius)
                        .modifier(TVLoginFocus(cornerRadius: PosterMetrics.cornerRadius))
                }
                .buttonStyle(TVPlainButtonStyle())
                .focusEffectDisabled()
                #else
                factRow(row)
                #endif
            }
        }
    }

    private var rowSpacing: CGFloat {
        #if os(tvOS)
        22
        #else
        16
        #endif
    }

    private func factRow(_ row: TitleMoreRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.label)
                #if os(tvOS)
                .font(.system(size: 20, weight: .semibold))
                #else
                .font(.footnote)
                #endif
                .foregroundStyle(.white.opacity(0.48))
            Text(row.value)
                #if os(tvOS)
                .font(.system(size: 26))
                #else
                .font(.body)
                #endif
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
