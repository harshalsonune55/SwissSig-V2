import Foundation
import SwiftUI

enum ArticleSentiment {
    case positive
    case watch
    case neutral

    var label: String {
        switch self {
        case .positive: return "Positive"
        case .watch: return "Watch"
        case .neutral: return "Neutral"
        }
    }

    var color: Color {
        switch self {
        case .positive: return AppTheme.signalGood
        case .watch: return AppTheme.signalBad
        case .neutral: return AppTheme.signalNeutral
        }
    }

    /// Label used for the mint-green badge on the feed card, matching the reference
    /// app's signalBadge(): Watch stays "Watch", Positive becomes "Bullish", else "Neutral".
    var badgeLabel: String {
        switch self {
        case .watch: return "Watch"
        case .positive: return "Bullish"
        case .neutral: return "Neutral"
        }
    }
}

/// Lightweight keyword-heuristic insight generation, ported from the reference
/// Android app's InsightGenerator.java (no ML model, no network call).
enum ArticleInsight {
    private static let positiveKeywords = [
        "rally", "gain", "beat", "growth", "surge", "record", "optimism", "upgrade",
    ]
    private static let watchKeywords = [
        "fall", "drop", "loss", "miss", "risk", "warning", "selloff", "slump", "cut",
    ]

    static func summary(for article: Article) -> String {
        var text = (article.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = article.title.trimmingCharacters(in: .whitespacesAndNewlines)

        if text.count < 55 || text.caseInsensitiveCompare(title) == .orderedSame {
            let source = article.sourceName ?? "the wire"
            text = "Latest update from \(source): \(title)"
        }

        return truncated(text, to: summaryLimit)
    }

    /// How much of a story's own text the card shows.
    ///
    /// Was 180 characters, which filled about three of the six lines the card has room for
    /// and left the rest of the panel blank. This is sized to the space that actually
    /// exists: roughly fifty characters a line at the card's width and type size.
    private static let summaryLimit = 320

    /// Cuts at the last word boundary before the limit rather than mid-word — the old
    /// version sliced at exactly 177 characters and regularly ended on half a word.
    private static func truncated(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }

        let hardCutoff = text.index(text.startIndex, offsetBy: limit)
        let head = text[..<hardCutoff]

        // Only honour the word boundary if it is reasonably close to the limit; a passage
        // with no spaces near the end should still be cut rather than returned whole.
        if let lastSpace = head.lastIndex(of: " "), head.distance(from: lastSpace, to: head.endIndex) < 24 {
            return text[..<lastSpace].trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }

        return head.trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    static func sentiment(for article: Article) -> ArticleSentiment {
        let text = ((article.title) + " " + (article.description ?? "")).lowercased()

        if positiveKeywords.contains(where: text.contains) {
            return .positive
        }
        if watchKeywords.contains(where: text.contains) {
            return .watch
        }
        return .neutral
    }
}
