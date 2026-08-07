import SwiftUI

/// Rank earned from total reading activity. Purely local — it reflects how much the
/// reader has swiped through, not a comparison against anyone else.
struct UserRank: Equatable {
    let title: String
    let symbol: String
    let tint: Color
    /// Swipes needed to reach this rank.
    let threshold: Int
    /// Swipes needed for the next rank, or nil at the top.
    let nextThreshold: Int?

    static let ladder: [(title: String, symbol: String, tint: Color, threshold: Int)] = [
        ("Newcomer", "leaf.fill", Color(hex: 0x8A8A8A), 0),
        ("Skimmer", "newspaper.fill", Color(hex: 0x5AA9E6), 25),
        ("Reader", "book.fill", Color(hex: 0x42D66B), 100),
        ("Analyst", "chart.line.uptrend.xyaxis", Color(hex: 0xF5C542), 300),
        ("Editor", "star.fill", Color(hex: 0xFF9F45), 750),
        ("Oracle", "crown.fill", Color(hex: 0xC77DFF), 1500),
    ]

    static func forActivity(_ total: Int) -> UserRank {
        var current = ladder[0]
        var next: Int?

        for (offset, tier) in ladder.enumerated() where total >= tier.threshold {
            current = tier
            next = offset + 1 < ladder.count ? ladder[offset + 1].threshold : nil
        }

        return UserRank(
            title: current.title,
            symbol: current.symbol,
            tint: current.tint,
            threshold: current.threshold,
            nextThreshold: next
        )
    }

    /// 0–1 through the current tier, for the progress bar.
    func progress(for total: Int) -> Double {
        guard let nextThreshold, nextThreshold > threshold else { return 1 }
        let span = Double(nextThreshold - threshold)
        return min(1, max(0, Double(total - threshold) / span))
    }

    func progressLabel(for total: Int) -> String {
        guard let nextThreshold else { return "Highest rank reached" }
        return "\(nextThreshold - total) more to \(Self.ladder.first { $0.threshold == nextThreshold }?.title ?? "next rank")"
    }
}
