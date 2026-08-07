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
