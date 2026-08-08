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

    private let artworkHeight: CGFloat = 300
    private let corner: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow

            // Two lines are *reserved* whether or not the title needs them. Without this a
            // one-line title makes a shorter card, and the carousel then shows neighbours at
            // different heights with their artwork visibly out of line.
            Text(hackathon.title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)

            Text(subtitle ?? " ")
                .font(.system(size: 15))
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(1)

            artworkCard
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Header

    private var eyebrow: some View {
        Text(eyebrowText)
            .font(.system(size: 13, weight: .heavy))
            .tracking(0.4)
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

    private var eyebrowTint: Color {
        switch hackathon.timeline {
        case .closingSoon: return AppTheme.signalBad
        case .openNow: return AppTheme.signalLive
        case .upcoming: return AppTheme.textSecondary
        }
    }

    /// The organisation running it, or failing that where it runs — never both, since the
    /// line is a single-line subtitle and the frosted row already carries the location.
    private var subtitle: String? {
        if let organization = hackathon.organization, !organization.isEmpty { return organization }
        return hackathon.location.isEmpty ? nil : hackathon.location
    }

    // MARK: - Artwork

    private var artworkCard: some View {
        Color.clear
            .overlay { artwork }
            .frame(height: artworkHeight)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(alignment: .bottom) { frostedRow }
            .overlay(alignment: .topTrailing) { heart }
            .overlay(alignment: .topLeading) { artworkActions }
            .overlay {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 1)
            }
            .overlay { burst }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
            // Double tap first so the single tap doesn't swallow the sequence.
            .onTapGesture(count: 2) { likeByDoubleTap() }
            .onTapGesture { onOpenDetails() }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(hackathon.title). \(eyebrowText).")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: isLiked ? "Remove like" : "Like", onToggleLike)
    }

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
                .padding(.horizontal, 22)
                // Keeps the artwork clear of the frosted row rather than tucked behind it.
                .padding(.bottom, 78)
                .padding(.top, 60)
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
                .padding(.bottom, 60)
        }
    }

    // MARK: - Frosted row

    /// The App Store's product row: mark, the two facts worth reading at a glance, and the
    /// action, over a frosted strip so it stays legible on any artwork.
    private var frostedRow: some View {
        HStack(spacing: 12) {
            rowMark

            VStack(alignment: .leading, spacing: 2) {
                Text(hackathon.prize ?? hackathon.statusLabel.capitalized)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(hackathon.prize == nil ? AppTheme.textPrimary : Color(hex: 0xFFC85C))
                    .lineLimit(1)
                Text(hackathon.rowSubtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
            }

            Spacer(minLength: 8)

            // One action here, as the App Store has it. The teammates and discussion
            // buttons used to sit in this row too, and between them they squeezed the row's
            // text down to "Adobe U…", "Closes Oct…" and a button reading "Vi…". They now
            // live on the artwork, where they have room.
            Button(action: onOpenDetails) {
                Text("View")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 22)
                    .frame(height: 36)
                    .background(Color.white, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("View details for \(hackathon.title)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    /// Teammates and discussion, as glass chips on the artwork opposite the heart.
    ///
    /// Up here they get their own space and read as things belonging to the event, rather
    /// than competing with the title for room in the strip below.
    private var artworkActions: some View {
        HStack(spacing: 8) {
            if let onFindTeammates {
                Button(action: onFindTeammates) {
                    HStack(spacing: 5) {
                        Image(systemName: readyCount > 0 ? "person.2.fill" : "person.badge.plus")
                            .font(.system(size: 12, weight: .semibold))
                        if readyCount > 0 {
                            Text("\(readyCount)")
                                .font(.system(size: 13, weight: .bold))
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(readyCount > 0 ? AppTheme.signalLive : .white)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(.black.opacity(0.35), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 1))
                    .contentShape(Capsule())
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
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(.black.opacity(0.35), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Discussion for \(hackathon.title)")
            }
        }
        .padding(14)
    }

    private var rowMark: some View {
        Color.clear
            .overlay {
                AsyncImage(url: hackathon.thumbnailURL) { image in
                    image.resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                } placeholder: {
                    hackathon.sourceTint.opacity(0.4)
                }
            }
            .frame(width: 46, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(.white.opacity(0.15), lineWidth: 1)
            )
    }

    // MARK: - Liking

    private var heart: some View {
        Button(action: toggleLike) {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(.system(size: 17, weight: .semibold))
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
        .padding(12)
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
        VStack(spacing: 28) {
            HackathonFeatureCardView(
                hackathon: .preview(),
                isLiked: false,
                onToggleLike: {},
                onOpenDetails: {}
            )
            HackathonFeatureCardView(
                hackathon: .preview(id: "2", title: "ETHGlobal Bangkok", prize: nil, state: "upcoming", timeLeft: nil, source: "Devfolio"),
                isLiked: true,
                onToggleLike: {},
                onOpenDetails: {}
            )
        }
        .padding(.horizontal, 20)
    }
    .preferredColorScheme(.dark)
}
