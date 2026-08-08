import Foundation

/// A reader's comment on a story or a clip.
///
/// Keyed by the article's `externalId`, which is the same hashed-URL identity saved
/// articles use — and which video clips share, so one thread type serves both surfaces.
struct Comment: Codable, Identifiable, Hashable {
    let id: String
    let externalId: String
    let body: String
    let createdAt: String
    let authorName: String
    /// True for the reader's own comments, which are the only ones they may delete.
    let isMine: Bool

    var postedAt: Date? {
        // Was a bare ISO8601DateFormatter, which cannot parse the fractional seconds the
        // backend sends — so every comment's relative time silently rendered as empty.
        WireDate.parse(createdAt)
    }
}
