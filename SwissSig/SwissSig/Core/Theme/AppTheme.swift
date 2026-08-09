import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(red: r, green: g, blue: b, opacity: alpha)
    }
}

enum AppTheme {
    static let background = Color.black
    static let surface = Color(hex: 0x141414)
    static let surfaceRaised = Color(hex: 0x1C1C1C)
    static let border = Color(hex: 0x2B2B2B)

    // MARK: - Surface hierarchy
    //
    // Three deliberate levels, so a reader can tell the page from a section from a control
    // without reading any of them. Every one is **opaque**.
    //
    // That is the whole point. The hackathons page lit its surfaces with translucent glass
    // and `.ultraThinMaterial`, which meant the ambient wash passed straight through and a
    // card's edge disappeared into whatever colour the artwork happened to be. The news
    // deck has never had the problem because `SwipeCardView` paints a solid fill, draws one
    // border and casts one shadow — it is legible over any wash because the wash cannot get
    // into it. These are the dark equivalents of that.

    /// The page itself. Black, and the dominant tone of the app.
    static let canvas = Color.black
    /// A group of content lifted off the canvas.
    static let surfaceSection = Color(hex: 0x121214)
    /// A card's content panel — the step the eye should land on first.
    static let surfaceCard = Color(hex: 0x161619)
    /// Something you can touch: a filter chip, a small control.
    static let surfaceControl = Color(hex: 0x1F1F23)

    /// The edge of a card or control. Strong enough to survive a bright ambient wash behind
    /// it, weak enough not to read as a drawn outline.
    static let borderStrong = Color.white.opacity(0.12)
    /// A line *inside* a surface, between two rows of the same group.
    static let borderSubtle = Color.white.opacity(0.07)

    static let textPrimary = Color.white
    static let textSecondary = Color(hex: 0xBDBDBD)
    static let textTertiary = Color(hex: 0x8A8A8A)

    /// Like / positive sentiment.
    static let signalGood = Color(hex: 0x42D66B)
    /// Dislike / negative sentiment.
    static let signalBad = Color(hex: 0xFF5A5A)
    /// Skip / watch sentiment.
    static let signalNeutral = Color(hex: 0xF5C542)
    /// "Happening now" — the pulsing marker on an online hackathon. Distinct from the
    /// sentiment colours on purpose: this reports a state, not a judgement.
    static let signalLive = Color(hex: 0x3FA9FF)
}
