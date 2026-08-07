import SwiftUI

/// One hackathon as a large card: artwork on top, the facts underneath.
///
/// The card draws itself and nothing else — the deck above owns the gestures, the stacking
/// and the index. Keeping it passive is what lets three of them be on screen at once
/// without three gesture recognisers competing.
struct HackathonCardView: View {
    let hackathon: Hackathon
    let cardSize: CGSize
    let isLiked: Bool
    /// Only the front card reacts to anything; the ones behind are scenery.
    let isActive: Bool
    let onOpenDetails: () -> Void

    /// Proportion of the card given to the artwork — image on top, details below, at
    /// roughly half each.
    private let mediaFraction: CGFloat = 0.47

    private var isCompact: Bool { cardSize.height < 570 }
    private var mediaHeight: CGFloat {
        (cardSize.height * (isCompact ? 0.43 : mediaFraction)).rounded()
    }

    var body: some View {
        VStack(spacing: 0) {
            banner
            details
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(AppTheme.border, lineWidth: 1)
        )
        // Restrained rather than dramatic: the stack behind already gives depth.
        .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
    }

    // MARK: - Artwork

    private var banner: some View {
        Color.clear
            .overlay { artwork }
            .frame(width: cardSize.width, height: mediaHeight)
            .clipped()
            .overlay(alignment: .bottom) {
                // Only as much scrim as the prize needs to stay legible; several sponsors
                // use white artwork.
                LinearGradient(
                    colors: [.clear, .black.opacity(0.5), .black.opacity(0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 78)
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) { prizeLabel }
            .overlay(alignment: .topTrailing) { heart }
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
    /// copy fills the wide media area while a fitted copy keeps sponsor marks uncropped.
    private func artworkComposition(_ image: Image) -> some View {
        ZStack {
            image
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .blur(radius: 20)
                .scaleEffect(1.08)
                .overlay(.black.opacity(0.34))

            image
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .padding(12)
        }
        .clipped()
    }

    /// Shown when a listing has no usable artwork at all, so the card still reads as a card
    /// rather than a hole.
    private var artworkFallback: some View {
        AppTheme.surfaceRaised
            .overlay {
                Image(systemName: "trophy")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(AppTheme.textTertiary)
            }
    }

    @ViewBuilder
    private var prizeLabel: some View {
        if let prize = hackathon.prize {
            Text(prize)
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(Color(hex: 0xFFC85C))
                .shadow(color: .black.opacity(0.85), radius: 4, y: 1)
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
        }
    }

    /// Filled and tinted once liked. Scales on change so the tap that set it is felt as
    /// well as seen.
    private var heart: some View {
        Image(systemName: isLiked ? "heart.fill" : "heart")
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(isLiked ? AppTheme.signalBad : .white)
            .shadow(color: .black.opacity(0.6), radius: 4)
            .frame(width: 42, height: 42)
            .background(.black.opacity(0.35), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 1))
            .scaleEffect(isLiked ? 1.14 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.45), value: isLiked)
            .padding(14)
            .accessibilityLabel(isLiked ? "Liked" : "Not liked")
    }

    // MARK: - Details

    private var details: some View {
        VStack(alignment: .leading, spacing: isCompact ? 7 : 10) {
            tagRow

            Text(hackathon.title)
                .font(.system(size: isCompact ? 18 : 21, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)

            if let organization = hackathon.organization {
                Text(organization)
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.textTertiary)
                    .lineLimit(1)
            }

            VStack(alignment: .leading, spacing: 7) {
                if !hackathon.dates.isEmpty {
                    detailRow(icon: "calendar", label: hackathon.dates)
                }
                detailRow(
                    icon: hackathon.isOnline ? "globe" : "mappin.and.ellipse",
                    label: hackathon.location,
                    tint: hackathon.isOnline ? AppTheme.signalLive : AppTheme.textSecondary
                )
                if hackathon.participants > 0 {
                    detailRow(icon: "person.2.fill", label: hackathon.participantsLabel)
                }
            }

            Spacer(minLength: isCompact ? 3 : 8)

            detailsButton
        }
        .padding(.horizontal, 18)
        .padding(.top, isCompact ? 10 : 14)
        .padding(.bottom, isCompact ? 10 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var tagRow: some View {
        HStack(spacing: 7) {
            tag(hackathon.source.uppercased(), tint: hackathon.sourceTint)
            tag(
                hackathon.statusLabel,
                tint: hackathon.isOpen ? AppTheme.signalGood : AppTheme.signalNeutral
            )
            Spacer(minLength: 0)
        }
    }

    private func tag(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .heavy))
            .tracking(0.5)
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(tint.opacity(0.45), lineWidth: 1))
    }

    private func detailRow(icon: String, label: String, tint: Color = AppTheme.textSecondary) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 17)
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    /// The only tappable control on the card, so a tap anywhere else can mean "like".
    private var detailsButton: some View {
        Button(action: onOpenDetails) {
            HStack(spacing: 6) {
                Text("View details")
                    .font(.system(size: 14, weight: .bold))
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(Color.white, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isActive)
        .accessibilityLabel("View details for \(hackathon.title)")
    }
}
