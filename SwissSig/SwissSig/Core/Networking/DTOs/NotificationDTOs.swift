import Foundation

struct NotificationListResponseDTO: Decodable {
    let notifications: [AppNotification]
    let unread: Int
    let page: Int
    let pageSize: Int
    let total: Int
    let hasMore: Bool?
}

struct UnreadCountResponseDTO: Decodable {
    let unread: Int
}
