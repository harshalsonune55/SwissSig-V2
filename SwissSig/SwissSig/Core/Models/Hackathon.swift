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

    /// A second colour for the ambient wash, so a fallback palette has some gradient to it
    /// rather than two copies of the same tone.
    var accentTint: Color {
        guard let theme = themes.first else { return sourceTint }
        return Hackathon.themeTint(for: theme)
    }

    /// Days until submissions close, but only where the source actually states one.
    ///
    /// Reading this field is not as simple as it looks. Devpost sends a real countdown,
    /// Unstop sends nothing at all, and Devfolio reuses `timeLeft` to carry its *tagline* —
    /// so a naive parse would file "Build the future of finance" under closing soon.
    /// Anything that isn't a recognisable duration is therefore treated as no deadline,
    /// which is the honest answer for two of the three sources.
    var daysRemaining: Int? {
        guard let timeLeft else { return nil }
        let text = timeLeft.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let match = text.wholeMatch(of: Hackathon.durationPattern) else { return nil }

        // "a day" and "an hour" carry no digits, so an unparsable count means one.
        let amount = Int(match.output.amount) ?? 1
        switch String(match.output.unit) {
        case "month": return amount * 30
        case "week": return amount * 7
        case "day": return amount
        // Anything measured in hours or less is closing today.
        default: return 0
        }
    }

    /// Deliberately strict: an optional leading qualifier, a count, a unit, and optionally
    /// the word the source ends with. A tagline matches none of it.
    private static let durationPattern = /(?:about\s+|almost\s+|less\s+than\s+|over\s+)?(?<amount>\d+|an?)\s+(?<unit>second|minute|hour|day|week|month)s?(?:\s+(?:left|remaining|to\s+go))?/

    /// Where this listing belongs in the sectioned list.
    var timeline: Timeline {
        guard isOpen else { return .upcoming }
        if let days = daysRemaining, days <= 7 { return .closingSoon }
        return .openNow
    }

    enum Timeline: String, Hashable {
        case closingSoon
        case openNow
        case upcoming
    }

    /// The one line of context a compact row has space for. A deadline earns the space
    /// ahead of the date range, since it is the thing that decides whether to act.
    var rowSubtitle: String {
        if let days = daysRemaining {
            switch days {
            case 0: return "Closing today"
            case 1: return "1 day left"
            default: return "\(days) days left"
            }
        }
        let parts = [dates, location].filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    /// "24,386" rather than "24386" — these run to five figures and read badly unbroken.
    private var formattedParticipants: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: participants)) ?? "\(participants)"
    }

    var participantsLabel: String {
        participants == 1 ? "1 participant" : "\(formattedParticipants) participants"
    }

    /// The one fact worth leading a feature card's frosted row with.
    ///
    /// Never the status. That slot used to fall back to "Open" or "Upcoming" whenever a
    /// listing had no prize, which was wrong twice over: the eyebrow above the card already
    /// reads OPEN NOW / UPCOMING / CLOSING IN N DAYS, and it put a status word in the
    /// position every other card uses for money. Two different kinds of thing in one place
    /// is what made the deck look uneven — roughly a third of listings hit it, since
    /// Devfolio publishes prize names but no amounts and so always sends `nil`.
    ///
    /// `nil` when a listing has neither a prize nor a participant count, in which case the
    /// row leads with its dates rather than inventing something to say.
    var headline: Headline? {
        if let prize, !prize.isEmpty { return .prize(prize) }
        return participants > 0 ? .participants("\(formattedParticipants) joined") : nil
    }

    enum Headline: Hashable {
        case prize(String)
        case participants(String)

        var text: String {
            switch self {
            case .prize(let value), .participants(let value): return value
            }
        }

        /// Gold is reserved for money. A head count is a fact, not a prize, and should not
        /// borrow the emphasis that tells the reader there is something to win.
        var isPrize: Bool {
            if case .prize = self { return true }
            return false
        }
    }
}

#if DEBUG
extension Hackathon {
    /// Stand-in listings for previews, covering the three timelines the sections split on
    /// plus the awkward cases — no prize, no artwork, and Devfolio's tagline arriving in
    /// the `timeLeft` field.
    static func preview(
        id: String = "preview-1",
        title: String = "Smart India Hackathon 2026",
        prize: String? = "$50,000",
        state: String = "open",
        timeLeft: String? = "6 days left",
        source: String = "Devpost",
        thumbnailUrl: String? = nil,
        participants: Int = 24386
    ) -> Hackathon {
        Hackathon(
            id: id,
            title: title,
            url: "https://example.com",
            dates: "Dec 11 - 15, 2026",
            thumbnailUrl: thumbnailUrl,
            location: "Online",
            isOnline: true,
            prize: prize,
            participants: participants,
            state: state,
            organization: "Ministry of Education",
            themes: ["Machine Learning/AI"],
            timeLeft: timeLeft,
            source: source
        )
    }
}
#endif

/// A chip in the row above the carousel, narrowing what the page shows.
///
/// Themes are carried as a plain string rather than an enum because the sources keep
/// extending that vocabulary — an enum would silently drop anything new.
enum HackathonCategory: Hashable, Identifiable {
    case all
    case online
    case inPerson
    case theme(String)

    var id: String {
        switch self {
        case .all: return "all"
        case .online: return "online"
        case .inPerson: return "in-person"
        case .theme(let name): return "theme:\(name)"
        }
    }

    var title: String {
        switch self {
        case .all: return "All"
        case .online: return "Online"
        case .inPerson: return "In person"
        case .theme(let name): return name
        }
    }

    var icon: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .online: return "globe"
        case .inPerson: return "mappin.and.ellipse"
        case .theme: return "tag.fill"
        }
    }

    // Deliberately no `tint`. Every filter used to carry its own colour — blue for Online,
    // orange for In person, and a hashed colour per theme — so the row read as a row of
    // competing signals rather than a control. Filters are neutral; selection is the only
    // state worth colouring, and white-on-black says it louder than any hue.

    func matches(_ hackathon: Hackathon) -> Bool {
        switch self {
        case .all: return true
        case .online: return hackathon.isOnline
        case .inPerson: return !hackathon.isOnline
        case .theme(let name):
            return hackathon.themes.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
    }
}

/// One titled run of listings under the featured carousel.
///
/// Carries its own listings rather than a predicate so the view and the "see all" screen
/// behind the chevron are guaranteed to be showing the same set.
struct HackathonSection: Identifiable, Hashable {
    let timeline: Hackathon.Timeline
    let hackathons: [Hackathon]

    var id: String { timeline.rawValue }

    /// Presentation only — the `timeline` cases and the grouping they drive are unchanged.
    /// Sentence case, and phrased as an editor would head a column rather than as a label.
    var title: String {
        switch timeline {
        case .closingSoon: return "Ending soon"
        case .openNow: return "Open for entries"
        case .upcoming: return "Coming up"
        }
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
