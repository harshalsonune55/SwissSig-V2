import Foundation

/// Something that happened which the reader should know about.
struct AppNotification: Codable, Identifiable, Hashable {
    let id: String
    let kind: String
    let actorId: String?
    let actorName: String?
    let actorAvatarIndex: Int?
    let externalId: String?
    let hackathonTitle: String?
    let detail: String?
    let targetId: String?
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
        case .other: return "bell.fill"
        }
    }

    /// Only a pending request is waiting on the reader to do something.
    var isActionable: Bool { category == .connectionRequest }
}
