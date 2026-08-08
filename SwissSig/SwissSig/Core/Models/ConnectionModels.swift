import Foundation

/// A request to connect, in either direction.
struct ConnectionRequestItem: Codable, Identifiable, Hashable {
    let id: String
    let externalId: String
    /// Read from the availability snapshot server-side, so it survives the listing ageing
    /// out of the upstream pool. Nil when nobody is on that hackathon's roster any more.
    let hackathonTitle: String?
    let message: String?
    let status: String
    let createdAt: String
    let person: TeammateProfile

    var sentAt: Date? { WireDate.parse(createdAt) }
}

/// An accepted connection, which is the only shape that carries contact details.
struct TeammateConnection: Codable, Identifiable, Hashable {
    let id: String
    let externalId: String
    let hackathonTitle: String?
    let connectedAt: String
    let person: TeammateProfile

    var madeAt: Date? { WireDate.parse(connectedAt) }
}

/// Parses the timestamps the backend sends.
///
/// Two formatters, and both are needed. Postgres renders `2026-08-08T15:41:09.411Z` when
/// there is a fractional part and `2026-08-08T15:41:09Z` when there is not, and an
/// `ISO8601DateFormatter` matches one or the other but never both — a parser configured
/// `.withFractionalSeconds` returns nil for a whole-second date just as readily as a default
/// one returns nil for a fractional date.
///
/// The default formatter alone is what made every timestamp in the discussion room render
/// as `[--:--]`.
enum WireDate {
    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let whole = ISO8601DateFormatter()

    /// Held as statics because these are read once per row per redraw; building a formatter
    /// each time is a real cost in a scrolling list.
    static func parse(_ value: String) -> Date? {
        fractional.date(from: value) ?? whole.date(from: value)
    }
}
