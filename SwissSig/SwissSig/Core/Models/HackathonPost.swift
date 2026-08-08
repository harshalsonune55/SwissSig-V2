import Foundation

/// One message in a hackathon's shared discussion room.
struct HackathonPost: Codable, Identifiable, Hashable {
    let id: String
    let body: String
    let createdAt: String
    /// Present here, unlike on `Comment`, which deliberately never carries a user id. A
    /// discussion post has to be able to open its author's profile and be reported against
    /// them, and in this feature the profile is public by design — discoverability is the
    /// whole point, so attributability is not the leak it would be on an article thread.
    let authorId: String
    let authorName: String
    let isMine: Bool

    /// The message this one answers. The quoted author and text are stored on the reply
    /// itself rather than looked up, so a quote still reads after the original is deleted.
    let replyToId: String?
    let replyToAuthorName: String?
    let replyToExcerpt: String?

    var isReply: Bool { replyToExcerpt != nil }

    var postedAt: Date? { WireDate.parse(createdAt) }

    /// The prompt handle, e.g. "ada" in `ada@hack:~$`.
    var handle: String { TerminalStyle.handle(for: authorName) }
}

extension HackathonPost {
    /// A copy with `isMine` corrected.
    ///
    /// The server broadcasts one payload to every reader of a room and marks it `isMine`
    /// for its author; every other recipient has to fix it, because it is the one field
    /// whose answer depends on who is looking.
    func markingMine(_ mine: Bool) -> HackathonPost {
        HackathonPost(
            id: id,
            body: body,
            createdAt: createdAt,
            authorId: authorId,
            authorName: authorName,
            isMine: mine,
            replyToId: replyToId,
            replyToAuthorName: replyToAuthorName,
            replyToExcerpt: replyToExcerpt
        )
    }
}
