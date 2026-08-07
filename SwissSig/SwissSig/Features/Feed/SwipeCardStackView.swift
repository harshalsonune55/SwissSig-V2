import SwiftUI

struct SwipeCardStackView: View {
    let articles: [Article]
    @Binding var buttonTrigger: CardOutcome?
    let onDecided: (Article, CardOutcome) -> Void
    /// Raised by a card whose photo could not be fetched, so the feed can drop it.
    let onImageUnavailable: (Article) -> Void
    /// How far into a downward pull the top card is, 0...1.
    let onPullProgress: (CGFloat) -> Void
    /// The top card was pulled down and released: fetch the latest news.
    let onPullRefresh: () -> Void
    /// The top card was double tapped: save the story in place.
    let onDoubleTapLike: (Article) -> Void
    /// The comment button on a card was pressed.
    let onComment: (Article) -> Void

    private let maxVisibleCards = 3
    /// Vertical drop between stacked cards.
    private let stackStep: CGFloat = 10
    /// Never let a card get wider than this, so the layout still looks like a card on iPad.
    private let maxCardWidth: CGFloat = 430

    private var visibleArticles: [Article] {
        Array(articles.prefix(maxVisibleCards))
    }

    var body: some View {
        GeometryReader { proxy in
            let cardSize = cardSize(in: proxy.size)

            ZStack {
                ForEach(Array(visibleArticles.enumerated().reversed()), id: \.element.id) { index, article in
                    SwipeCardView(
                        article: article,
                        isTopCard: index == 0,
                        cardSize: cardSize,
                        onDecided: { outcome in onDecided(article, outcome) },
                        onImageUnavailable: { onImageUnavailable(article) },
                        // Only the top card is draggable, so only it can report a pull.
                        onPullProgress: index == 0 ? onPullProgress : { _ in },
                        onPullRefresh: index == 0 ? onPullRefresh : {},
                        onDoubleTapLike: { onDoubleTapLike(article) },
                        onComment: { onComment(article) },
                        externalTrigger: index == 0 ? $buttonTrigger : .constant(nil)
                    )
                    .scaleEffect(1 - (CGFloat(index) * 0.04))
                    .offset(y: CGFloat(index) * stackStep)
                    .zIndex(Double(maxVisibleCards - index))
                    .allowsHitTesting(index == 0)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        // Keyed on the top card rather than on `articles.map(\.id)`, which built a fresh
        // array of every id on each layout pass purely to be compared. A snappier spring
        // than the default, so the deck resettles in step with the swipe rather than
        // drifting after it.
        .animation(.spring(response: 0.3, dampingFraction: 0.82), value: articles.first?.id)
    }

    /// One fixed footprint shared by every card in the stack, derived from the space the
    /// stack was handed rather than from any article's content.
    private func cardSize(in available: CGSize) -> CGSize {
        let width = min(available.width, maxCardWidth)
        // Leave room for the offset of the cards sitting behind the top one.
        let heightBudget = available.height - CGFloat(maxVisibleCards - 1) * stackStep
        let height = max(300, min(heightBudget, width * 1.55))
        return CGSize(width: width.rounded(), height: height.rounded())
    }
}
