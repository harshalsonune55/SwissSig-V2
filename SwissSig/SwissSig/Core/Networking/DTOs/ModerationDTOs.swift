import Foundation

struct BlockUserRequest: Encodable {
    let userId: String
}

struct BlockedUser: Codable, Identifiable, Hashable {
    let userId: String
    let displayName: String
    let blockedAt: String

    var id: String { userId }
    var blockedOn: Date? { WireDate.parse(blockedAt) }
}

struct BlockedListResponseDTO: Decodable {
    let blocked: [BlockedUser]
}

struct BlockResponseDTO: Decodable {
    let blocked: Bool
}

struct ReportRequest: Encodable {
    let targetType: String
    let targetId: String
    let reason: String
    let detail: String?
}

struct ReportResponseDTO: Decodable {
    let reported: Bool
}

/// Mirrors the server's `ReportReason` enum.
enum ReportReason: String, CaseIterable, Identifiable {
    case spam = "SPAM"
    case harassment = "HARASSMENT"
    case inappropriate = "INAPPROPRIATE"
    case impersonation = "IMPERSONATION"
    case other = "OTHER"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .spam: return "Spam or scam"
        case .harassment: return "Harassment or bullying"
        case .inappropriate: return "Inappropriate content"
        case .impersonation: return "Pretending to be someone else"
        case .other: return "Something else"
        }
    }
}
