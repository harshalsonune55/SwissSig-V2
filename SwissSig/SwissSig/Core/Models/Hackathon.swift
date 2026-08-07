import SwiftUI

/// A hackathon listing.
struct Hackathon: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let url: String
    /// Human-readable submission window, e.g. "Dec 11 - 15, 2026".
    let dates: String
    let thumbnailUrl: String?
    let location: String
    let isOnline: Bool
    /// Total prize pool, already stripped of the source's markup.
    let prize: String?
    let participants: Int
    /// "open" means submissions are being accepted now.
    let state: String
    let organization: String?
    let themes: [String]
    let timeLeft: String?
    /// Which index this listing came from.
    let source: String

    var isOpen: Bool { state == "open" }

    var statusLabel: String {
        switch state.lowercased() {
        case "open": return "OPEN"
        case "closed", "ended": return "CLOSED"
        default: return "UPCOMING"
        }
    }

    /// Each index gets its own tint so a mixed deck reads as several catalogues rather
    /// than one. Taken from each site's own brand colour.
    var sourceTint: Color {
        switch source {
        case "Devpost": return Color(hex: 0x00B0C7)
        case "Unstop": return Color(hex: 0xE8505B)
        case "Devfolio": return Color(hex: 0x3770FF)
        default: return AppTheme.textSecondary
        }
    }

    /// A stable colour per theme, so the same tag is always the same colour without a
    /// hand-written table for a vocabulary the sources keep extending.
    static func themeTint(for theme: String) -> Color {
        let palette: [UInt32] = [
            0x5B8DEF, 0xE86A92, 0x3FBF7F, 0xF2A03D, 0x9B6DD6, 0x2FB6C4, 0xE2685C, 0x6FB03F,
        ]
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in theme.lowercased().utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return Color(hex: palette[Int(hash % UInt64(palette.count))])
    }

    var thumbnailURL: URL? {
        guard let thumbnailUrl else { return nil }
        return URL(string: thumbnailUrl)
    }

    /// A larger rendition of the same artwork.
    ///
    /// Devpost serves the listing thumbnail at 200×200 but usually also has a 300×300
    /// `large` alongside it — worth taking, since the card banner is far wider than either.
    /// It is *not* always present, so the view falls back to `thumbnailURL` when this 404s
    /// rather than the server paying for a existence check on every listing.
    var highResThumbnailURL: URL? {
        guard let thumbnailUrl, let last = thumbnailUrl.split(separator: "/").last else { return nil }
        return URL(string: thumbnailUrl.replacingOccurrences(of: "/\(last)", with: "/large.png"))
    }

    var eventURL: URL? { URL(string: url) }

    /// "24,386" rather than "24386" — these run to five figures and read badly unbroken.
    var participantsLabel: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        let count = formatter.string(from: NSNumber(value: participants)) ?? "\(participants)"
        return participants == 1 ? "1 participant" : "\(count) participants"
    }
}

struct HackathonListResponseDTO: Decodable {
    let hackathons: [Hackathon]
    let page: Int
    let pageSize: Int
    let totalResults: Int
    let hasMore: Bool?
    let degraded: Bool?
}
