import SwiftUI
import UIKit

/// One hackathon given the full-width treatment at the top of the tab: an eyebrow and
/// title that sit *above* the artwork, then the artwork itself with a frosted row across
/// its foot carrying the prize and the way in.
///
/// The header scrolls with the card rather than sitting over it, so a title never has to
/// win a legibility fight with a sponsor's photograph.
struct HackathonFeatureCardView: View {
    let hackathon: Hackathon
    let isLiked: Bool
    /// How many people have said they're ready to team up here. Zero hides the pill.
    var readyCount: Int = 0
    let onToggleLike: () -> Void
    let onOpenDetails: () -> Void
    var onFindTeammates: (() -> Void)?
    var onOpenDiscussion: (() -> Void)?

    /// Re-stamped on each like so the burst replays rather than finding its state already
    /// where it wants it.
    @State private var likeBurst: UUID?

    /// The card's total height, held constant across the carousel.
    ///
    /// Constant *somewhere* is not optional: the carousel is as tall as its tallest page, so
    /// if cards differ the section heading below them moves every time you swipe. The
    /// question is only where the slack goes. Reserving empty text lines puts it inside the
    /// panel, where a one-line title leaves an obvious hole. Giving it to the artwork hides
    /// it completely — the image is `.fill`-cropped, so 40pt more or less of it is invisible.
    private let cardHeight: CGFloat = 392

    /// One contained object: artwork on top, an opaque panel of detail beneath it.
    ///
    /// The eyebrow, title and organiser used to sit *above* the card on the page background,
    /// which left the reader with two things — a floating block of text, and a picture — and
    /// no signal that they were about the same hackathon. Bringing them inside gives the page
    /// one dominant element and gives the title an opaque ground to sit on, so it no longer
    /// has to stay legible against whatever colour the wash happens to be.
    ///
    /// The structure is `SwipeCardView`'s, which is the reason the news deck reads cleanly
    /// over the same ambient lighting: solid fill, one radius, one hairline border, one soft
    /// shadow. Dark rather than white, because this page stays dark.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Flexible: the panel below takes the height it needs and the artwork gets
            // whatever is left, which is what keeps every card the same size.
            //
            // Drawn *into* a `Color.clear` rather than sized directly. A `.fill` aspect ratio
            // reports a layout size larger than the space it was offered, so framing the
            // image itself lets it push the card wider than the page — which it promptly did,
            // bleeding the artwork and the title off both edges. `Color.clear` has no
            // intrinsic size, so it accepts the proposal exactly and the image is clipped
            // into it.
            Color.clear
                .overlay { artwork }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .overlay(alignment: .topLeading) { artworkActions }
                .overlay(alignment: .topTrailing) { heart }
                .overlay { burst }

            detailPanel
        }
        .frame(height: cardHeight)
        .background(AppTheme.surfaceCard)
        .clipShape(RoundedRectangle(cornerRadius: AppMetrics.featureRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppMetrics.featureRadius, style: .continuous)
                .strokeBorder(AppTheme.borderStrong, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.55), radius: 18, y: 10)
        .contentShape(RoundedRectangle(cornerRadius: AppMetrics.featureRadius, style: .continuous))
        // Double tap first so the single tap doesn't swallow the sequence.
        .onTapGesture(count: 2) { likeByDoubleTap() }
        .onTapGesture { onOpenDetails() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(hackathon.title). \(eyebrowText).")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: isLiked ? "Remove like" : "Like", onToggleLike)
    }

    // MARK: - Detail panel

    /// Everything the reader needs in one column, ordered by what decides whether to act:
    /// status, then name, then who is running it, then the facts, then the way in.
    private var detailPanel: some View {
        VStack(alignment: .leading, spacing: AppMetrics.s) {
            eyebrow

            Text(hackathon.title)
                .font(AppType.cardTitle)
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            if let organizer {
                Text(organizer)
                    .font(AppType.subhead)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }

            Divider()
                .overlay(AppTheme.borderSubtle)
                .padding(.vertical, AppMetrics.xs)

            factsRow
        }
        .padding(AppMetrics.l)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Header

    /// A point smaller than it was, with wider tracking. All-caps reads a size larger than it
    /// measures, so at 13 heavy this was competing with the subtitle underneath it for the
    /// reader's eye — and an eyebrow's whole job is to be read second.
    private var eyebrow: some View {
        Text(eyebrowText)
            .font(AppType.eyebrow)
            .tracking(0.6)
            .foregroundStyle(eyebrowTint)
            .lineLimit(1)
    }

    private var eyebrowText: String {
        switch hackathon.timeline {
        case .closingSoon:
            guard let days = hackathon.daysRemaining else { return "CLOSING SOON" }
            return days <= 0 ? "CLOSING TODAY" : "CLOSING IN \(days) DAY\(days == 1 ? "" : "S")"
        case .openNow:
            return "OPEN NOW"
        case .upcoming:
            return "UPCOMING"
        }
    }

    /// At most **one** accent in the detail panel, and urgency outranks money.
    ///
    /// Left to themselves a red-or-blue status and a gold prize both fire on the same card,
    /// which is two things claiming to be the most important on a panel sitting under an
    /// already colourful poster. So: closing soon takes red and the prize goes quiet; a card
    /// with a real prize lets the money be the accent and the status goes quiet; only a card
    /// with neither gets blue for being open. Upcoming is never coloured.
    private var eyebrowTint: Color {
        if hackathon.timeline == .closingSoon { return AppTheme.signalBad }
        if hackathon.headline?.isPrize == true { return AppTheme.textSecondary }
        return hackathon.timeline == .openNow ? AppTheme.signalLive : AppTheme.textSecondary
    }

    /// Gold only when nothing more urgent is already using the panel's one accent.
    private var showsPrizeAccent: Bool {
        hackathon.headline?.isPrize == true && hackathon.timeline != .closingSoon
    }

    /// Who is running it, and only that.
    ///
    /// It used to fall back to the location, which read as a second fact but was the same
    /// one the facts row already ends with — a card for a listing with no organiser said
    /// "India" under the title and "… · India" two lines below it. If there is no organiser
    /// the line is simply absent.
    private var organizer: String? {
        guard let organization = hackathon.organization, !organization.isEmpty else { return nil }
        return organization
    }

    // MARK: - Artwork

    /// Prefers the larger rendition and falls back to the standard one, since roughly a
    /// quarter of listings have no `large` variant.
    private var artwork: some View {
        AsyncImage(url: hackathon.highResThumbnailURL) { phase in
            switch phase {
            case .success(let image):
                artworkComposition(image)
            case .failure:
                AsyncImage(url: hackathon.thumbnailURL) { fallbackPhase in
                    switch fallbackPhase {
                    case .success(let fallback): artworkComposition(fallback)
                    default: artworkFallback
                    }
                }
            default:
                artworkFallback
            }
        }
    }

    /// Source feeds frequently provide square logos rather than banners. A softly enlarged
    /// copy fills the wide area while a fitted copy keeps sponsor marks uncropped.
    private func artworkComposition(_ image: Image) -> some View {
        ZStack {
            image
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .blur(radius: 24)
                .scaleEffect(1.1)
                .overlay(.black.opacity(0.3))

            image
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                // Even inset all round. The bottom used to be held 78pt clear so the artwork
                // was not tucked behind the frosted strip; that strip is now a panel below
                // the image, so the picture gets the whole frame back.
                .padding(.horizontal, AppMetrics.xl)
                .padding(.vertical, AppMetrics.l)
        }
        .clipped()
    }

    /// Shown when a listing has no usable artwork at all, so the card still reads as a card
    /// rather than a hole.
    private var artworkFallback: some View {
        LinearGradient(
            colors: [hackathon.sourceTint.opacity(0.55), AppTheme.surfaceRaised],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            Image(systemName: "trophy")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    // MARK: - Facts

    /// The two facts worth reading at a glance, and the way in.
    ///
    /// Deliberately unequal: the prize (or head count) is the line that decides interest, so
    /// it gets weight and, where it is money, the one accent colour on the card. The dates
    /// and location sit under it as supporting text. They used to be the same size, over a
    /// frosted strip on top of the artwork, where both were routinely truncated to
    /// "Closes Sep 13, 2026 · In p…".
    private var factsRow: some View {
        HStack(alignment: .center, spacing: AppMetrics.m) {
            VStack(alignment: .leading, spacing: AppMetrics.xs / 2) {
                if let headline = hackathon.headline {
                    Text(headline.text)
                        .font(AppType.strong)
                        .foregroundStyle(showsPrizeAccent ? Color(hex: 0xFFC85C) : AppTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    Text(hackathon.rowSubtitle)
                        .font(AppType.subhead)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    // Nothing to lead with, so the dates take the primary line rather than
                    // sitting under an empty one.
                    Text(hackathon.rowSubtitle)
                        .font(AppType.strong)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: AppMetrics.s)

            Button(action: onOpenDetails) {
                Text("View")
                    .font(AppType.button)
                    .foregroundStyle(.black)
                    .padding(.horizontal, AppMetrics.xl)
                    .frame(height: AppMetrics.controlHeight)
                    .background(Color.white, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("View details for \(hackathon.title)")
        }
    }

    /// Teammates and discussion, as glass chips on the artwork opposite the heart.
    ///
    /// Up here they get their own space and read as things belonging to the event, rather
    /// than competing with the title for room in the strip below.
    /// Teammates and discussion, as **one** control on the artwork.
    ///
    /// They were two separate floating pills, which — with the heart opposite — put three
    /// competing objects on top of the poster. One cluster with a divider between its halves
    /// reads as a single toolbar belonging to the card, and leaves the heart as the only
    /// independent control up here. Both halves stay separately tappable.
    private var artworkActions: some View {
        HStack(spacing: 0) {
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
                    // Neutral. A blue count here was a third accent colour on an already
                    // colourful poster, for a number that is informational, not urgent.
                    .foregroundStyle(.white)
                    .padding(.horizontal, AppMetrics.m)
                    .frame(height: AppMetrics.tapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    readyCount > 0
                        ? "\(readyCount) ready to connect for \(hackathon.title)"
                        : "Find teammates for \(hackathon.title)"
                )
            }

            if onFindTeammates != nil && onOpenDiscussion != nil {
                Rectangle()
                    .fill(.white.opacity(0.18))
                    .frame(width: 1, height: 18)
            }

            if let onOpenDiscussion {
                Button(action: onOpenDiscussion) {
                    Image(systemName: "terminal.fill")
                        .font(AppType.glyphSmall)
                        .foregroundStyle(.white)
                        .frame(width: AppMetrics.tapTarget, height: AppMetrics.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Discussion for \(hackathon.title)")
            }
        }
        // Substantially opaque rather than a light scrim, so the cluster is legible over a
        // white poster as well as a dark one, without a blur layer.
        .background(Color.black.opacity(0.72), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 1))
        .clipShape(Capsule())
        .padding(AppMetrics.m)
    }

    // MARK: - Liking

    private var heart: some View {
        Button(action: toggleLike) {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(AppType.glyph)
                .foregroundStyle(isLiked ? AppTheme.signalBad : .white)
                .shadow(color: .black.opacity(0.6), radius: 4)
                .frame(width: 38, height: 38)
                .background(.black.opacity(0.32), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
                .scaleEffect(isLiked ? 1.12 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.45), value: isLiked)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(AppMetrics.m)
        .accessibilityLabel(isLiked ? "Remove like" : "Like")
    }

    @ViewBuilder
    private var burst: some View {
        if let likeBurst {
            // The same burst the feed uses for a liked story, so a like feels the same
            // wherever it is given.
            LikeBurstView(trigger: likeBurst)
                .transition(.opacity)
        }
    }

    /// A double tap only ever adds a like — the heart is how one is taken back. Toggling
    /// here would mean an over-eager second double tap silently undid the first.
    private func likeByDoubleTap() {
        if !isLiked {
            onToggleLike()
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        likeBurst = UUID()
    }

    private func toggleLike() {
        let willLike = !isLiked
        onToggleLike()
        if willLike { likeBurst = UUID() }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

#Preview("Feature card") {
    ZStack {
        AmbientBackdrop(palette: AmbientPalette(primary: Color(hex: 0x00B0C7), secondary: Color(hex: 0x5B8DEF)))
        VStack(spacing: AppMetrics.sectionGap) {
            HackathonFeatureCardView(
                hackathon: .preview(),
                isLiked: false,
                onToggleLike: {},
                onOpenDetails: {}
            )
            // No prize — Devfolio publishes prize names but no amounts, so this is a third
            // of the deck. Leads with the head count, never with "Upcoming".
            HackathonFeatureCardView(
                hackathon: .preview(id: "2", title: "ETHGlobal Bangkok", prize: nil, state: "upcoming", timeLeft: nil, source: "Devfolio"),
                isLiked: true,
                onToggleLike: {},
                onOpenDetails: {}
            )
            // Neither prize nor head count: the dates take the primary line.
            HackathonFeatureCardView(
                hackathon: .preview(id: "3", title: "Unstop CodeSprint", prize: nil, timeLeft: nil, source: "Unstop", participants: 0),
                isLiked: false,
                onToggleLike: {},
                onOpenDetails: {}
            )
        }
        .padding(.horizontal, AppMetrics.gutter)
    }
    .preferredColorScheme(.dark)
}
