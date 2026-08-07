import SwiftUI
import UIKit

/// The swipe deck: one readable card, two hinted behind it, driven by vertical gestures.
///
/// Deliberately not a paging `ScrollView`. The stack has to be visible *behind* the active
/// card and each layer scaled and faded by its depth, which a scroll view cannot express —
/// it lays its pages out end to end. Owning the index here also makes the boundary
/// behaviour (resist at the first and last card) and the mid-animation guard explicit
/// rather than something fought out of a scroll view's physics.
struct HackathonDeckView: View {
    let hackathons: [Hackathon]
    @Binding var index: Int
    let isLiked: (Hackathon) -> Bool
    let onToggleLike: (Hackathon) -> Void
    let onOpenDetails: (Hackathon) -> Void
    /// Raised as the deck advances so the next page can be fetched before the stack runs out.
    let onReachIndex: (Int) -> Void

    @State private var dragOffset: CGFloat = 0
    /// Blocks a second transition while one is still running, which is what stops a rapid
    /// flurry of swipes from skipping several cards at once.
    @State private var isAnimating = false

    /// How many cards are hinted behind the active one.
    private let visibleBehind = 2
    /// Vertical peek per layer. The sketch shows each card just clearing the one in front.
    private let layerPeek: CGFloat = 12
    private let layerScale: CGFloat = 0.045
    private let layerFade: Double = 0.22

    /// Distance past which a release advances rather than snapping back.
    private let commitDistance: CGFloat = 110
    /// A quick flick counts even if it never travelled the full distance.
    private let commitVelocity: CGFloat = 480

    private var isFirst: Bool { index == 0 }
    private var isLast: Bool { index >= hackathons.count - 1 }

    var body: some View {
        GeometryReader { proxy in
            let cardSize = cardSize(in: proxy.size)

            ZStack {
                // Drawn back to front so the active card ends up on top without needing
                // an explicit zIndex per layer.
                ForEach(layerIndices.reversed(), id: \.self) { cardIndex in
                    let depth = cardIndex - index

                    HackathonCardView(
                        hackathon: hackathons[cardIndex],
                        cardSize: cardSize,
                        isLiked: isLiked(hackathons[cardIndex]),
                        isActive: depth == 0,
                        onOpenDetails: { onOpenDetails(hackathons[cardIndex]) }
                    )
                    .scaleEffect(1 - layerScale * CGFloat(depth))
                    .offset(y: offsetY(forDepth: depth, cardHeight: cardSize.height))
                    .opacity(1 - layerFade * Double(depth))
                    // Only the front card takes touches; the hints behind are scenery.
                    .allowsHitTesting(depth == 0)
                    .accessibilityHidden(depth != 0)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            // Tap first, then the drag at ordinary priority. `highPriorityGesture` here
            // handed the drag the whole touch sequence and the tap never fired at all, so
            // the card could not be liked. At ordinary priority a stationary touch reaches
            // the tap, while anything that travels 12pt becomes a swipe — and a real swipe
            // moves far enough that the tap can no longer match.
            .onTapGesture {
                guard hackathons.indices.contains(index) else { return }
                toggleLike(hackathons[index])
            }
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        guard !isAnimating else { return }
                        dragOffset = resisted(value.translation.height)
                    }
                    .onEnded { value in
                        guard !isAnimating else { return }
                        finish(
                            translation: value.translation.height,
                            velocity: value.predictedEndTranslation.height,
                            cardHeight: cardSize.height
                        )
                    }
            )
            .animation(.interactiveSpring(response: 0.34, dampingFraction: 0.82), value: index)
            .animation(dragOffset == 0 ? .interactiveSpring(response: 0.3, dampingFraction: 0.8) : nil, value: dragOffset)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Hackathon cards. Swipe up for the next, down for the previous. Tap to like.")
    }

    // MARK: - Layout

    /// The active card plus the layers hinted behind it, clamped to what exists.
    private var layerIndices: [Int] {
        let upper = min(index + visibleBehind, hackathons.count - 1)
        guard index <= upper else { return [] }
        return Array(index...upper)
    }

    private func offsetY(forDepth depth: Int, cardHeight: CGFloat) -> CGFloat {
        // The active card follows the finger; the ones behind sit at their resting peek and
        // creep forward slightly as it is dragged away, which is what sells the stack.
        guard depth > 0 else { return dragOffset }

        // Scaling happens about the centre, which lifts a card's bottom edge by half the
        // height it loses. Without adding that back the peek is swallowed whole and the
        // stack is invisible — the layers sit *inside* the front card's silhouette.
        let scaleInset = cardHeight * layerScale * CGFloat(depth) / 2
        let settled = layerPeek * CGFloat(depth) + scaleInset
        let advance = min(abs(dragOffset) / commitDistance, 1) * layerPeek
        return settled - advance
    }

    /// Leaves room for the peeking layers so the stack never overflows its container.
    private func cardSize(in available: CGSize) -> CGSize {
        let width = min(available.width, 430)
        // The deepest layer sits `layerPeek * n` below the front card once its scale inset
        // is added back, so that much has to come out of the card's own height.
        let reserved = layerPeek * CGFloat(visibleBehind) * 2 + 8
        // Never demand more height than the parent can provide. This matters on compact
        // phones where the tab bar, safe area and accessibility text can leave less than
        // 300pt for the deck.
        let height = max(0, available.height - reserved)
        return CGSize(width: width.rounded(), height: height.rounded())
    }

    // MARK: - Gesture

    /// Rubber-bands at the ends: the deck still moves so the gesture is acknowledged, but
    /// it clearly will not go anywhere.
    private func resisted(_ translation: CGFloat) -> CGFloat {
        let atEdge = (translation < 0 && isLast) || (translation > 0 && isFirst)
        return atEdge ? translation / 4 : translation
    }

    private func finish(translation: CGFloat, velocity: CGFloat, cardHeight: CGFloat) {
        let goingUp = translation < 0
        let travelled = abs(translation) > commitDistance || abs(velocity) > commitVelocity

        guard travelled, goingUp ? !isLast : !isFirst else {
            withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.8)) { dragOffset = 0 }
            return
        }

        isAnimating = true

        let exitDistance = max(cardHeight + 80, 700)

        withAnimation(.easeOut(duration: 0.18)) {
            // Carries the card off the top before the index changes, so the swap is hidden
            // behind the card's own exit rather than appearing as a jump.
            dragOffset = goingUp ? -exitDistance : exitDistance
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            index += goingUp ? 1 : -1
            onReachIndex(index)
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()

            if goingUp {
                // The next card was already visible under the departing card.
                dragOffset = 0
                isAnimating = false
            } else {
                // A previous card returns from above, rather than replacing the current
                // card in-place after it leaves through the bottom.
                dragOffset = -exitDistance
                withAnimation(.interactiveSpring(response: 0.34, dampingFraction: 0.84)) {
                    dragOffset = 0
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) {
                    isAnimating = false
                }
            }
        }
    }

    private func toggleLike(_ hackathon: Hackathon) {
        onToggleLike(hackathon)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
