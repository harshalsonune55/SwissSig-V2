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
    let likeCount: Int
    let isLiked: Bool

    /// The comment this one answers, quoted at write time so it outlives the original.
    let replyToId: String?
    let replyToAuthorName: String?
    let replyToExcerpt: String?

    var isReply: Bool { replyToExcerpt != nil }

    var postedAt: Date? {
        // Was a bare ISO8601DateFormatter, which cannot parse the fractional seconds the
        // backend sends — so every comment's relative time silently rendered as empty.
        WireDate.parse(createdAt)
    }
}

extension Comment {
    /// A copy with the heart flipped. `Comment` is a `let`-only wire type, so an optimistic
    /// update rebuilds it rather than mutating in place.
    func withLike(_ liked: Bool, count: Int) -> Comment {
        Comment(
            id: id,
            externalId: externalId,
            body: body,
            createdAt: createdAt,
            authorName: authorName,
            isMine: isMine,
            likeCount: max(0, count),
            isLiked: liked,
            replyToId: replyToId,
            replyToAuthorName: replyToAuthorName,
            replyToExcerpt: replyToExcerpt
        )
    }
}
