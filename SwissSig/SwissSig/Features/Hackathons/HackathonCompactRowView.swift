import SwiftUI

/// One listing in a section beneath the carousel: mark, two lines, and the heart.
///
/// The App Store puts its action button on the right of this row. Ours is the heart rather
/// than a second way to open the listing, because tapping the row already does that and a
/// like is the only thing the row can't otherwise offer.
struct HackathonCompactRowView: View {
    let hackathon: Hackathon
    let isLiked: Bool
    let onToggleLike: () -> Void
    let onOpenDetails: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            mark

            VStack(alignment: .leading, spacing: 3) {
                Text(hackathon.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Text(hackathon.rowSubtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(subtitleTint)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let prize = hackathon.prize {
                Text(prize)
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(Color(hex: 0xFFC85C))
                    .lineLimit(1)
            }

            heart
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpenDetails)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(hackathon.title). \(hackathon.rowSubtitle).")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: isLiked ? "Remove like" : "Like", onToggleLike)
    }

    /// A deadline is the one subtitle worth colouring — everything else is context.
    private var subtitleTint: Color {
        hackathon.timeline == .closingSoon ? AppTheme.signalBad : AppTheme.textTertiary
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
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(.white.opacity(0.1), lineWidth: 1)
            )
    }

    private var heart: some View {
        Button(action: onToggleLike) {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isLiked ? AppTheme.signalBad : AppTheme.textTertiary)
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
    ZStack {
        AppTheme.background
        VStack(spacing: 0) {
            HackathonCompactRowView(
                hackathon: .preview(title: "HackMIT 2026", timeLeft: "2 days left"),
                isLiked: false, onToggleLike: {}, onOpenDetails: {}
            )
            Divider().overlay(AppTheme.border)
            // Devfolio sends its tagline in `timeLeft`; this must NOT read as a deadline.
            HackathonCompactRowView(
                hackathon: .preview(id: "2", title: "Build the future of onchain finance", prize: nil, timeLeft: "Ship something people want", source: "Devfolio"),
                isLiked: true, onToggleLike: {}, onOpenDetails: {}
            )
            Divider().overlay(AppTheme.border)
            HackathonCompactRowView(
                hackathon: .preview(id: "3", title: "Unstop CodeSprint", prize: "₹2,00,000", state: "upcoming", timeLeft: nil, source: "Unstop"),
                isLiked: false, onToggleLike: {}, onOpenDetails: {}
            )
        }
        .padding(.horizontal, 20)
    }
    .preferredColorScheme(.dark)
}
