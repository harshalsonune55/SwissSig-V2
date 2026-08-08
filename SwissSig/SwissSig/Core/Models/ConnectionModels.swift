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

    var sentAt: Date? { ISO8601DateFormatter.shared.date(from: createdAt) }
}

/// An accepted connection, which is the only shape that carries contact details.
struct TeammateConnection: Codable, Identifiable, Hashable {
    let id: String
    let externalId: String
    let hackathonTitle: String?
    let connectedAt: String
    let person: TeammateProfile

    var madeAt: Date? { ISO8601DateFormatter.shared.date(from: connectedAt) }
}

extension ISO8601DateFormatter {
    /// One shared formatter. Constructing one per access — as `Comment.postedAt` does — is
    /// a per-row, per-frame allocation, which a scrolling list of requests would pay for
    /// continuously.
    static let shared = ISO8601DateFormatter()
}
