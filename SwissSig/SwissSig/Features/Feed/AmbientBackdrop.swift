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

    var body: some View {
        ZStack {
            AppTheme.background

            // Overall wash — this is what makes the *whole* background take on the
            // card's colour instead of only the corners glowing.
            LinearGradient(
                colors: [
                    palette.primary.opacity(0.30),
                    palette.secondary.opacity(0.20),
                    AppTheme.background,
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            GeometryReader { proxy in
                let span = max(proxy.size.width, proxy.size.height)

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
