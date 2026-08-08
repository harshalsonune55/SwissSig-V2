import Foundation

/// Something that happened which the reader should know about.
struct AppNotification: Codable, Identifiable, Hashable {
    let id: String
    let kind: String
    let actorId: String?
    let actorName: String?
    let actorAvatarIndex: Int?
    let externalId: String?
    /// The hackathon or the story this concerns.
    let subjectTitle: String?
    let detail: String?
    let targetId: String?
    /// "ACCEPTED" or "DECLINED" once the reader has answered. Nil while it still asks.
    let resolution: String?
    let isRead: Bool
    let createdAt: String

    var happenedAt: Date? { WireDate.parse(createdAt) }

    /// Unknown kinds decode rather than fail, so an older build meeting a newer server
    /// shows an unfamiliar notification plainly instead of breaking the whole feed.
    var category: Category { Category(rawValue: kind) ?? .other }

    enum Category: String {
        case connectionRequest = "CONNECTION_REQUEST"
        case connectionAccepted = "CONNECTION_ACCEPTED"
        case discussionReply = "DISCUSSION_REPLY"
        case discussionReplyToYou = "DISCUSSION_REPLY_TO_YOU"
        case hackathonDeadline = "HACKATHON_DEADLINE"
        case commentLike = "COMMENT_LIKE"
        case commentReply = "COMMENT_REPLY"
        case other
    }

    /// A face for the row: the person who caused it, or a stable one from the hackathon
    /// when nobody did.
    var avatar: Avatar {
        if let actorAvatarIndex { return Avatar(index: actorAvatarIndex) }
        if let actorId { return Avatar.forKey(actorId) }
        return Avatar.forKey(externalId)
    }

    var headline: String {
        switch category {
        case .connectionRequest: return "\(actorName ?? "Someone") wants to team up"
        case .connectionAccepted: return "\(actorName ?? "Someone") accepted your request"
        case .discussionReply: return "New messages"
        case .discussionReplyToYou: return "\(actorName ?? "Someone") replied to you"
        case .hackathonDeadline: return "Closing soon"
        case .commentLike: return "\(actorName ?? "Someone") liked your comment"
        case .commentReply: return "\(actorName ?? "Someone") replied to your comment"
        case .other: return actorName ?? "Something happened"
        }
    }

    var symbol: String {
        switch category {
        case .connectionRequest: return "person.badge.plus"
        case .connectionAccepted: return "checkmark"
        case .discussionReply: return "terminal.fill"
        case .discussionReplyToYou: return "arrowshape.turn.up.left.fill"
        case .hackathonDeadline: return "clock.fill"
        case .commentLike: return "heart.fill"
        case .commentReply: return "bubble.left.fill"
        case .other: return "bell.fill"
        }
    }

    /// Only an *unanswered* request is waiting on the reader.
    var isActionable: Bool { category == .connectionRequest && resolution == nil }

    /// What the reader did, once they have done it.
    var outcome: String? {
        switch resolution {
        case "ACCEPTED": return "You accepted"
        case "DECLINED": return "You declined"
        default: return nil
        }
    }

    /// Which half of the notifications tab this belongs in.
    ///
    /// Derived from the kind rather than stored. The split is a presentation choice, and a
    /// column would have to be kept in step with it every time a kind is added.
    var section: Section {
        switch category {
        case .commentLike, .commentReply: return .news
        default: return .hackathons
        }
    }

    enum Section: String, CaseIterable {
        case hackathons = "Hackathons"
        case news = "News"
    }

    /// Whether tapping this should open the story's comment thread.
    var opensComments: Bool {
        (category == .commentLike || category == .commentReply) && externalId != nil
    }

    /// Whether tapping this should open the hackathon's discussion room.
    var opensDiscussion: Bool {
        (category == .discussionReply || category == .discussionReplyToYou) && externalId != nil
    }
}
