import Combine
import SwiftUI

/// Shared ambient state. The feed writes the palette of whichever card is on top and
/// the shell renders it behind everything, so the whole screen — including the glass
/// nav bar — is lit by the story the reader is currently looking at.
@MainActor
final class AmbientController: ObservableObject {
    @Published private(set) var palette: AmbientPalette = .neutral

    func update(to palette: AmbientPalette) {
        guard palette != self.palette else { return }
        self.palette = palette
    }

    /// Pulls the palette for an article's photo, falling back to neutral for articles
    /// with no image or an image that fails to load.
    func update(for article: Article?) async {
        guard let url = article?.imageURL else {
            update(to: .neutral)
            return
        }
        let palette = await ArticleImageStore.shared.palette(for: url) ?? .neutral
        update(to: palette)
    }
}

/// Room lighting for the app: a black base washed with the two colours sampled from the
/// current card's photo. Every layer is a soft gradient, so a palette change crossfades
/// as one continuous shift of light rather than a visible repaint.
struct AmbientBackdrop: View {
    let palette: AmbientPalette
    /// Where the light is allowed to fall.
    var spread: Spread = .full

    enum Spread {
        /// Lights the whole screen. What the feed wants, where one card fills the view.
        case full
        /// Pools the light around the upper third and lets it fall away to black below.
        ///
        /// The hackathons page has a bright feature carousel at the top over a long list of
        /// small rows. Washing the whole page tints those rows and flattens the separation
        /// between the two; concentrating the glow where the artwork actually is keeps the
        /// list reading as a list.
        case aroundTop
    }

    var body: some View {
        ZStack {
            AppTheme.background

            // Overall wash — this is what makes the *whole* background take on the
            // card's colour instead of only the corners glowing.
            LinearGradient(
                colors: [
                    palette.primary.opacity(spread == .full ? 0.30 : 0.34),
                    palette.secondary.opacity(spread == .full ? 0.20 : 0.16),
                    AppTheme.background,
                ],
                startPoint: .top,
                endPoint: spread == .full ? .bottom : .center
            )

            GeometryReader { proxy in
                let span = max(proxy.size.width, proxy.size.height)

                switch spread {
                case .full:
                    // Two offset pools of light, top-leading and bottom-trailing, so the
                    // wash has direction and depth.
                    RadialGradient(
                        colors: [palette.primary.opacity(0.55), .clear],
                        center: UnitPoint(x: 0.1, y: 0.08),
                        startRadius: 0,
                        endRadius: span * 0.85
                    )

                    RadialGradient(
                        colors: [palette.secondary.opacity(0.45), .clear],
                        center: UnitPoint(x: 0.95, y: 0.85),
                        startRadius: 0,
                        endRadius: span * 0.8
                    )

                    // A tighter, brighter core behind the card itself.
                    RadialGradient(
                        colors: [palette.primary.opacity(0.28), .clear],
                        center: UnitPoint(x: 0.5, y: 0.45),
                        startRadius: 0,
                        endRadius: span * 0.55
                    )

                case .aroundTop:
                    // One pool centred on the carousel, and a cooler one off its shoulder
                    // so the glow has a direction rather than reading as a spotlight.
                    RadialGradient(
                        colors: [palette.primary.opacity(0.62), .clear],
                        center: UnitPoint(x: 0.5, y: 0.20),
                        startRadius: 0,
                        endRadius: span * 0.5
                    )

                    RadialGradient(
                        colors: [palette.secondary.opacity(0.40), .clear],
                        center: UnitPoint(x: 0.08, y: 0.04),
                        startRadius: 0,
                        endRadius: span * 0.4
                    )

                    // Black by the time the first section heading arrives — the carousel is
                    // roughly the top two fifths of the page, so the light is fully out at
                    // 0.44. Graded rather than cut: a hard end reads as a band across the
                    // page, which is the opposite of the intent.
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: AppTheme.background.opacity(0.5), location: 0.30),
                            .init(color: AppTheme.background, location: 0.44),
                            .init(color: AppTheme.background, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
        }
        .animation(.easeInOut(duration: 0.85), value: palette)
        .ignoresSafeArea()
    }
}

#Preview {
    AmbientBackdrop(
        palette: AmbientPalette(primary: Color(hex: 0xE0653A), secondary: Color(hex: 0x2E6BE0))
    )
}
