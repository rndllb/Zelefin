import SwiftUI

struct PlaybackStatsOverlay: View {
    let snapshot: PlaybackStatsSnapshot

    var body: some View {
        #if os(tvOS)
        tvBody
        #else
        phoneBody
        #endif
    }

    #if os(tvOS)
    /// Wide two-column card so every section stays on screen — no scrolling.
    private var tvBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(minimum: 340), spacing: 28, alignment: .top),
                        GridItem(.flexible(minimum: 340), spacing: 28, alignment: .top)
                    ],
                    alignment: .leading,
                    spacing: 16
                ) {
                    ForEach(snapshot.sections) { section in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(section.title)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.bottom, 2)
                            ForEach(section.rows, id: \.label) { row in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(row.label)
                                        .foregroundStyle(.white.opacity(0.55))
                                        .frame(width: 118, alignment: .leading)
                                    Text(row.value)
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.85)
                                }
                                .font(.system(size: 14, weight: .medium).monospaced())
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(20)
                .frame(width: 920, alignment: .topLeading)
                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.white.opacity(0.16), lineWidth: 1)
                }
                Spacer(minLength: 0)
                    .allowsHitTesting(false)
            }
            Spacer(minLength: 0)
                .allowsHitTesting(false)
        }
        .padding(.leading, 20)
        .padding(.top, 100)
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AppLanguage.string("player.playback_stats", default: "Playback Stats"))
    }
    #endif

    #if !os(tvOS)
    private var phoneBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                ScrollView(showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(snapshot.sections) { section in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(section.title)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                ForEach(section.rows, id: \.label) { row in
                                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                                        Text(row.label)
                                            .foregroundStyle(.white.opacity(0.55))
                                            .frame(width: 88, alignment: .leading)
                                        Text(row.value)
                                            .foregroundStyle(.white)
                                            .textSelection(.enabled)
                                    }
                                    .font(.caption.monospaced())
                                }
                            }
                        }
                    }
                    .padding(14)
                }
                .scrollIndicators(.visible)
                .frame(maxWidth: 360)
                .containerRelativeFrame(.vertical, alignment: .top) { height, _ in
                    min(420, max(160, height - 160))
                }
                .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.white.opacity(0.12), lineWidth: 0.8)
                }
                Spacer(minLength: 0)
                    .allowsHitTesting(false)
            }
            Spacer(minLength: 0)
                .allowsHitTesting(false)
        }
        .padding(.leading, 16)
        .padding(.top, 72)
        .padding(.bottom, 16)
    }
    #endif
}
