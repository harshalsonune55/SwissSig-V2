import SwiftUI

/// One listing in a section beneath the carousel: mark, two lines, and the heart.
///
/// The App Store puts its action button on the right of this row. Ours is the heart rather
/// than a second way to open the listing, because tapping the row already does that and a
/// like is the only thing the row can't otherwise offer.
struct HackathonCompactRowView: View {
    let hackathon: Hackathon
    let isLiked: Bool
    /// How many people are ready to team up here. Zero still shows the button — somebody
    /// has to be first, and a control that only appears once it is already useful is one
    /// nobody discovers.
    var readyCount: Int = 0
    let onToggleLike: () -> Void
    let onOpenDetails: () -> Void
    var onFindTeammates: (() -> Void)?
    var onOpenDiscussion: (() -> Void)?

    private static let markSize: CGFloat = 56

    /// Where a divider between two of these rows should begin: inset to the text column
    /// rather than run full width, which is the difference between a grouped list and a
    /// table.
    static let dividerInset: CGFloat = AppMetrics.cardPadding + markSize + AppMetrics.m

    var body: some View {
        HStack(spacing: AppMetrics.m) {
            mark

            VStack(alignment: .leading, spacing: AppMetrics.xs) {
                Text(hackathon.title)
                    .font(AppType.rowTitle)
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                // The prize sits on the subtitle line rather than in its own column. As a
                // column it took a third of the width and left titles reading "Arm Create:
                // AI Optimization Challen…" — and the deadline matters more than the money
                // anyway, so it leads.
                HStack(spacing: AppMetrics.xs) {
                    factsLine
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Spacer(minLength: AppMetrics.s)

                    actions
                }
            }

            Spacer(minLength: AppMetrics.s)

            heart
        }
        .padding(.horizontal, AppMetrics.cardPadding)
        .padding(.vertical, AppMetrics.rowPaddingV)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpenDetails)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(hackathon.title). \(hackathon.rowSubtitle).")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: isLiked ? "Remove like" : "Like", onToggleLike)
    }

    /// The deadline and the prize as **one** run of text.
    ///
    /// They were two `Text`s in the `HStack`, and on a 390pt phone there is genuinely not
    /// enough room for both plus the two action chips. As siblings the stack hands out width
    /// first and `minimumScaleFactor` never gets a say, so whichever lost its priority
    /// argument was cut mid-word — "1 da…", then "$20,5…". Concatenated they are a single run
    /// that shrinks as a unit and stays whole, and `Text` keeps the per-run colour and weight
    /// so the deadline can still be red beside a white prize.
    private var factsLine: Text {
        var line = Text(hackathon.rowSubtitle)
            .font(AppType.subhead)
            .foregroundColor(subtitleTint)

        if let prize = hackathon.prize {
            line = line
                + Text(" · ").font(AppType.subhead).foregroundColor(AppTheme.textTertiary)
                // Not gold. Gold is the feature card's one accent for a real prize; repeating
                // it down a list of twenty rows spent the signal on ordinary metadata.
                + Text(prize).font(AppType.labelStrong).foregroundColor(AppTheme.textPrimary)
        }
        return line
    }

    /// Red means *act today*, and nothing else.
    ///
    /// It used to colour the whole `closingSoon` section, which is a seven-day window — so
    /// every row in the longest section on the page was red, and red stopped meaning
    /// anything. Two days is the point at which a reader can still realistically enter.
    private var subtitleTint: Color {
        guard let days = hackathon.daysRemaining, days <= 2 else { return AppTheme.textSecondary }
        return AppTheme.signalBad
    }

    private var mark: some View {
        Color.clear
            .overlay {
                AsyncImage(url: hackathon.thumbnailURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    default:
                        hackathon.sourceTint.opacity(0.35)
                            .overlay {
                                Image(systemName: "trophy.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                    }
                }
            }
            .frame(width: Self.markSize, height: Self.markSize)
            .clipShape(RoundedRectangle(cornerRadius: AppMetrics.thumbRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppMetrics.thumbRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.1), lineWidth: 1)
            )
    }

    /// Teammates and discussion, on the subtitle line rather than in the trailing column.
    ///
    /// Trailing they would compete with the title for width, which is the mistake the
    /// feature card had to be rescued from. Here they sit after the deadline and prize,
    /// which are short, and the title keeps the full row.
    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 2) {
            if let onFindTeammates {
                Button(action: onFindTeammates) {
                    HStack(spacing: AppMetrics.xs) {
                        Image(systemName: readyCount > 0 ? "person.2.fill" : "person.badge.plus")
                            .font(AppType.glyphSmall)
                        if readyCount > 0 {
                            Text("\(readyCount)")
                                .font(AppType.label)
                                .monospacedDigit()
                        }
                    }
                    // Neutral, count and all. A blue number on every row competed with the
                    // poster for attention and implied an urgency a roster size does not have.
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.horizontal, AppMetrics.xs + 2)
                    .frame(height: 30)
                    .background(AppTheme.surfaceControl, in: Capsule())
                    // The chip is 30pt so the row stays compact, but the *target* is 44pt.
                    // At 24 these were, as reported, essentially untappable.
                    .padding(.vertical, (AppMetrics.tapTarget - 30) / 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    readyCount > 0
                        ? "\(readyCount) ready to connect for \(hackathon.title)"
                        : "Find teammates for \(hackathon.title)"
                )
            }

            if let onOpenDiscussion {
                Button(action: onOpenDiscussion) {
                    Image(systemName: "terminal.fill")
                        .font(AppType.glyphSmall)
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(AppTheme.surfaceControl, in: Circle())
                        .padding(.vertical, (AppMetrics.tapTarget - 30) / 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Discussion for \(hackathon.title)")
            }
        }
    }

    /// Sized *below* the row's title on purpose. At 16 against a 15pt title the decoration
    /// outranked the thing it decorated, which is the sort of detail that makes a page feel
    /// off without it being obvious why.
    private var heart: some View {
        Button(action: onToggleLike) {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(AppType.glyph)
                .foregroundStyle(isLiked ? AppTheme.signalBad : AppTheme.textTertiary)
                // Kept at 34 rather than grown to the 44 target. The panel's own padding
                // already took 32pt off the title column, and a wider heart would take ten
                // more from the one thing on the row that most needs the width. The row
                // itself carries the like as an accessibility action, so this glyph is not
                // the only way to reach it.
                .frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        // Hidden from VoiceOver in favour of the row's own like action, so the row is one
        // stop rather than two.
        .accessibilityHidden(true)
    }
}

#Preview("Compact rows") {
    // Over the ambient wash rather than plain black, because that is where these rows
    // actually live and it is a harder background to stay legible against.
    let divider = Divider().overlay(AppTheme.border)

    return ZStack {
        AmbientBackdrop(
            palette: AmbientPalette(primary: Color(hex: 0x00B0C7), secondary: Color(hex: 0x5B8DEF)),
            spread: .aroundTop
        )
        VStack(spacing: 0) {
            HackathonCompactRowView(
                hackathon: .preview(title: "HackMIT 2026", timeLeft: "2 days left"),
                isLiked: false, onToggleLike: {}, onOpenDetails: {},
                onFindTeammates: {}, onOpenDiscussion: {}
            )
            divider
            // Devfolio sends its tagline in `timeLeft`; this must NOT read as a deadline.
            HackathonCompactRowView(
                hackathon: .preview(id: "2", title: "Build the future of onchain finance", prize: nil, timeLeft: "Ship something people want", source: "Devfolio"),
                isLiked: true, onToggleLike: {}, onOpenDetails: {},
                onFindTeammates: {}, onOpenDiscussion: {}
            )
            divider
            HackathonCompactRowView(
                hackathon: .preview(id: "3", title: "Unstop CodeSprint", prize: "₹2,00,000", state: "upcoming", timeLeft: nil, source: "Unstop"),
                isLiked: false, onToggleLike: {}, onOpenDetails: {},
                onFindTeammates: {}, onOpenDiscussion: {}
            )
        }
        .padding(.horizontal, AppMetrics.gutter)
    }
    .preferredColorScheme(.dark)
}
