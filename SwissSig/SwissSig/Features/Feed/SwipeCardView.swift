import SwiftUI
import UIKit

enum CardOutcome {
    case like
    case dislike
    case skip
}

struct SwipeCardView: View {
    let article: Article
    let isTopCard: Bool
    /// Fixed card footprint, decided by the stack from the space it was given. Every card
    /// uses the same size so the layout never shifts with an article's image or text.
    let cardSize: CGSize
    let onDecided: (CardOutcome) -> Void
    /// Called when the article's photo turns out to be unfetchable, so the feed can pull
    /// the card rather than leave a grey placeholder standing in for a story.
    let onImageUnavailable: () -> Void
    /// How far into a downward pull the card currently is, 0...1. Drives the refresh
    /// affordance above the deck; the card itself only reports, it does not draw it.
    let onPullProgress: (CGFloat) -> Void
    /// A downward pull carried past the threshold and released: fetch the latest news.
    let onPullRefresh: () -> Void
    /// Double tap on the card: save the story without swiping it away, so the reader can
    /// keep reading it.
    let onDoubleTapLike: () -> Void
    /// The comment button was pressed.
    let onComment: () -> Void
    /// Set externally (e.g. by tapping a like/skip/dislike button) to trigger the same
    /// fly-off animation as a completed drag gesture, without needing a live gesture.
    @Binding var externalTrigger: CardOutcome?

    @Environment(\.openURL) private var openURL
    @State private var dragOffset: CGSize = .zero
    /// True from the first movement until the finger lifts. While it is set the card is
    /// *not* animated: an animation on a value the finger is already driving makes the card
    /// trail behind the touch, which is exactly what reads as lag. The spring is only worth
    /// having once the gesture is over and the card has to travel on its own.
    @State private var isDragging = false
    @State private var loadedImage: UIImage?

    private let swipeThreshold: CGFloat = 120
    /// Set above `swipeThreshold` on purpose: a refresh throws the whole deck away, so it
    /// should take a deliberate pull rather than the same effort as skipping one story.
    private let pullThreshold: CGFloat = 150
    private let sentiment: ArticleSentiment

    /// Inset between the card edge and the media block.
    private let mediaInset: CGFloat = 6

    /// Card copy is set 10% above the reference design's sizes. Applied as one factor to
    /// every label so the type scale stays proportional rather than drifting per element.
    private static let textScale: CGFloat = 1.1

    private static func cardFont(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size * textScale, weight: weight)
    }

    private var mediaWidth: CGFloat { max(0, cardSize.width - mediaInset * 2) }
    private var mediaHeight: CGFloat { max(120, (cardSize.height * 0.44).rounded()) }

    init(
        article: Article,
        isTopCard: Bool,
        cardSize: CGSize,
        onDecided: @escaping (CardOutcome) -> Void,
        onImageUnavailable: @escaping () -> Void,
        onPullProgress: @escaping (CGFloat) -> Void,
        onPullRefresh: @escaping () -> Void,
        onDoubleTapLike: @escaping () -> Void,
        onComment: @escaping () -> Void,
        externalTrigger: Binding<CardOutcome?>
    ) {
        self.article = article
        self.isTopCard = isTopCard
        self.cardSize = cardSize
        self.onDecided = onDecided
        self.onImageUnavailable = onImageUnavailable
        self.onPullProgress = onPullProgress
        self.onPullRefresh = onPullRefresh
        self.onDoubleTapLike = onDoubleTapLike
        self.onComment = onComment
        self._externalTrigger = externalTrigger
        self.sentiment = ArticleInsight.sentiment(for: article)
    }

    // Reference-app card palette (the card stays white/light regardless of the app's
    // dark shell, matching the source design).
    private enum CardPalette {
        static let title = Color(hex: 0x111111)
        static let body = Color(hex: 0x2E2E2E)
        static let badgeBackground = Color(hex: 0xEAFBEF)
        static let badgeText = Color(hex: 0x111111)
        static let whatsappBackground = Color(hex: 0xF1FFF6)
        static let whatsappIcon = Color(hex: 0x1FA855)
        static let instagramBackground = Color(hex: 0xFFF3FB)
        static let instagramIcon = Color(hex: 0xC13584)
        static let threadsBackground = Color(hex: 0xF4F4F4)
        static let threadsIcon = Color(hex: 0x111111)
        static let tiktokBackground = Color(hex: 0xF0FDFF)
        static let tiktokIcon = Color(hex: 0x00B8C4)
        static let readBackground = Color(hex: 0x111111)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                articleImage

                Text(sentiment.badgeLabel)
                    .font(Self.cardFont(14, weight: .bold))
                    .foregroundStyle(CardPalette.badgeText)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(CardPalette.badgeBackground)
                    .clipShape(Capsule())
                    .padding(16)

                HStack {
                    Text("\(article.sourceName ?? "News")  |  \(relativeTime(article.publishedAt))")
                        .font(Self.cardFont(12, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    Image("VerifiedBadge")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 26, height: 26)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: mediaWidth, height: mediaHeight)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(mediaInset)

            VStack(alignment: .leading, spacing: 10) {
                Text(article.title)
                    .font(Self.cardFont(21, weight: .bold))
                    .foregroundStyle(CardPalette.title)
                    .lineLimit(3)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)

                Text(ArticleInsight.summary(for: article))
                    .font(Self.cardFont(15))
                    .foregroundStyle(CardPalette.body)
                    .lineLimit(6)
                    .minimumScaleFactor(0.9)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    socialButton(asset: "FaWhatsapp", background: CardPalette.whatsappBackground, tint: CardPalette.whatsappIcon, label: "Share on WhatsApp", action: shareToWhatsApp)
                    socialButton(asset: "FaInstagram", background: CardPalette.instagramBackground, tint: CardPalette.instagramIcon, label: "Share on Instagram", action: shareToInstagram)
                    socialButton(asset: "FaThreads", background: CardPalette.threadsBackground, tint: CardPalette.threadsIcon, label: "Share on Threads", action: shareToThreads)
                    socialButton(asset: "FaTiktok", background: CardPalette.tiktokBackground, tint: CardPalette.tiktokIcon, label: "Share on TikTok", action: shareToTikTok)

                    Button(action: onComment) {
                        Image(systemName: "bubble.right")
                            .font(Self.cardFont(15, weight: .semibold))
                            .foregroundStyle(CardPalette.title)
                            .frame(width: 40, height: 44)
                            .background(CardPalette.threadsBackground)
                            .overlay(Capsule().stroke(Color(hex: 0xEFEFEF), lineWidth: 1))
                            .clipShape(Capsule())
                    }
                    .accessibilityLabel("Comments")

                    Spacer(minLength: 4)

                    Button(action: openArticle) {
                        Text("Read")
                            .font(Self.cardFont(14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 76, height: 44)
                            .background(CardPalette.readBackground)
                            .clipShape(Capsule())
                    }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color(hex: 0x3A3A3A), Color(hex: 0x111111)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 3
                )
        )
        .shadow(color: .black.opacity(0.5), radius: 12, y: 8)
        .overlay { swipeStamp }
        .offset(x: dragOffset.width, y: dragOffset.height * 0.4)
        .rotationEffect(.degrees(Double(dragOffset.width / 20)))
        .onTapGesture(count: 2) {
            guard isTopCard else { return }
            onDoubleTapLike()
        }
        .gesture(isTopCard ? dragGesture : nil)
        .animation(isDragging ? nil : .interactiveSpring(response: 0.3, dampingFraction: 0.78), value: dragOffset)
        .onChange(of: externalTrigger) { _, newValue in
            guard let outcome = newValue else { return }
            commitSwipe(outcome)
            externalTrigger = nil
        }
    }

    /// Brand marks come from Font Awesome Free, stored in the asset catalog as vector
    /// SVGs with template rendering so they take the tint below.
    private func socialButton(asset: String, background: Color, tint: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(asset)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 17, height: 17)
                .foregroundStyle(tint)
                .frame(width: 40, height: 44)
                .background(background)
                .overlay(Capsule().stroke(Color(hex: 0xEFEFEF), lineWidth: 1))
                .clipShape(Capsule())
        }
        .accessibilityLabel(label)
    }

    /// The photo is drawn as an *overlay* on a zero-influence `Color.clear` base: an
    /// aspect-fill image reports its own (often huge) intrinsic size to the layout system,
    /// which previously stretched the whole card — and with it the entire feed — past the
    /// screen edges. As an overlay it can only paint inside the fixed media frame.
    private var articleImage: some View {
        Color.clear
            .overlay {
                if let loadedImage {
                    Image(uiImage: loadedImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .transition(.opacity)
                } else {
                    placeholderImage
                }
            }
            .frame(width: mediaWidth, height: mediaHeight)
            .clipped()
            .animation(.easeOut(duration: 0.25), value: loadedImage == nil)
            // Loaded through the shared store rather than AsyncImage so the photo is
            // fetched once and the ambient backdrop can reuse the same bytes to sample
            // its palette.
            // The backend already drops articles carrying no photo at all. This covers the
            // case it cannot see from the feed alone: a URL that is present but only fails
            // once actually fetched.
            .task(id: article.imageURL) {
                guard let url = article.imageURL else {
                    loadedImage = nil
                    onImageUnavailable()
                    return
                }
                switch await ArticleImageStore.shared.load(for: url) {
                case .loaded(let image):
                    loadedImage = image
                case .unusable:
                    loadedImage = nil
                    onImageUnavailable()
                case .transient:
                    // Deliberately keeps the card. Discarding on a dropped connection would
                    // burn every story in the deck, permanently, for a reader who simply
                    // walked into a lift.
                    loadedImage = nil
                }
            }
    }

    private var placeholderImage: some View {
        LinearGradient(colors: [Color(hex: 0xE9EEF2), Color(hex: 0x8F999F)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(
                Image(systemName: "newspaper")
                    .font(.system(size: 40))
                    .foregroundStyle(.white.opacity(0.8))
            )
    }

    @ViewBuilder
    private var swipeStamp: some View {
        let isMostlyVertical = abs(dragOffset.height) > abs(dragOffset.width) * 0.75

        if dragOffset.height < -20 && isMostlyVertical {
            stampLabel("SKIP", color: AppTheme.signalNeutral)
                .padding(.top, 24)
                .frame(maxWidth: .infinity, alignment: .top)
                .opacity(min(1, -dragOffset.height / swipeThreshold))
        } else if dragOffset.width > 20 {
            stampLabel("SAVE", color: Color(hex: 0x16A34A))
                .padding(.top, 24)
                .padding(.trailing, 24)
                .frame(maxWidth: .infinity, alignment: .topTrailing)
                .opacity(min(1, dragOffset.width / swipeThreshold))
        } else if dragOffset.width < -20 {
            // Not "dislike": an important story the reader skips past is not a story they
            // dislike. This is recommendation feedback, so it is worded as such.
            stampLabel("LESS LIKE THIS", color: Color(hex: 0xDC2626))
                .padding(.top, 24)
                .padding(.leading, 24)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .opacity(min(1, -dragOffset.width / swipeThreshold))
        }
    }

    private func stampLabel(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.white.opacity(0.85))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color, lineWidth: 3))
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var dragGesture: some Gesture {
        // Picks the gesture up on the first pixel of movement rather than after ten, so a
        // small deliberate nudge moves the card instead of being swallowed.
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                isDragging = true
                dragOffset = value.translation
                onPullProgress(pullProgress(for: value.translation))
            }
            .onEnded { value in
                let translation = value.translation
                let isMostlyVertical = abs(translation.height) > abs(translation.width) * 0.75
                isDragging = false
                onPullProgress(0)

                // One consistent language everywhere: right saves, left asks for less of
                // this, up moves on, down fetches the latest. The onboarding copy promised
                // exactly this and the gesture used to do the opposite.
                if translation.height < -swipeThreshold && isMostlyVertical {
                    commitSwipe(.skip)
                } else if translation.height > pullThreshold && isMostlyVertical {
                    // The card returns to the deck rather than flying off: the reader asked
                    // for new stories, not to dispose of this one. Whether it survives the
                    // refresh is the feed's decision, not the gesture's.
                    withAnimation(.spring()) {
                        dragOffset = .zero
                    }
                    onPullRefresh()
                } else if translation.width > swipeThreshold {
                    commitSwipe(.like)
                } else if translation.width < -swipeThreshold {
                    commitSwipe(.dislike)
                } else {
                    withAnimation(.spring()) {
                        dragOffset = .zero
                    }
                }
            }
    }

    /// Only a mostly-vertical downward drag counts, so a diagonal swipe towards save or
    /// dismiss does not light up the refresh affordance on its way.
    private func pullProgress(for translation: CGSize) -> CGFloat {
        guard translation.height > 0, abs(translation.height) > abs(translation.width) * 0.75 else { return 0 }
        return min(1, translation.height / pullThreshold)
    }

    func commitSwipe(_ outcome: CardOutcome) {
        isDragging = false

        let flyOff: CGSize
        switch outcome {
        case .like:
            flyOff = CGSize(width: 600, height: dragOffset.height)
        case .dislike:
            flyOff = CGSize(width: -600, height: dragOffset.height)
        case .skip:
            flyOff = CGSize(width: dragOffset.width, height: -900)
        }
        // Quicker than it was. The card only has to read as "gone"; holding the deck for
        // the full flight is what made rapid swiping feel like it was catching.
        withAnimation(.easeOut(duration: 0.24)) {
            dragOffset = flyOff
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            onDecided(outcome)
        }
    }

    private func openArticle() {
        guard let url = article.articleURL else { return }
        openURL(url)
    }

    /// Best-effort deep links into each app's share/compose flow. If the app isn't
    /// installed, `openURL` just no-ops rather than crashing.
    private func shareToWhatsApp() {
        let text = "\(article.title) \(article.url)"
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "whatsapp://send?text=\(encoded)") else { return }
        openURL(url)
    }

    private func shareToInstagram() {
        guard let url = URL(string: "instagram://app") else { return }
        openURL(url)
    }

    private func shareToThreads() {
        let text = "\(article.title) \(article.url)"
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "barcelona://create?text=\(encoded)") else { return }
        openURL(url)
    }

    private func shareToTikTok() {
        guard let url = URL(string: "snssdk1233://") else { return }
        openURL(url)
    }

    private func relativeTime(_ iso8601: String) -> String {
        guard let date = ISO8601DateFormatter().date(from: iso8601) else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
