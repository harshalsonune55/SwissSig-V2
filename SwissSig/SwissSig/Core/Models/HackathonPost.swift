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

    var postedAt: Date? { ISO8601DateFormatter.shared.date(from: createdAt) }

    /// The prompt handle, e.g. "ada" in `ada@hack:~$`.
    var handle: String { TerminalStyle.handle(for: authorName) }
}
