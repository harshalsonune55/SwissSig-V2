import Foundation

struct NewsFeedResponseDTO: Decodable {
    let articles: [Article]
    let page: Int
    let pageSize: Int
    let totalResults: Int
    /// Absent on older backend builds, in which case the client falls back to treating
    /// an empty page as the end of that query.
    let hasMore: Bool?
    /// True when the backend served what it could but a provider was unavailable, so a
    /// thin or exhausted feed can be explained rather than presented as "all caught up".
    let degraded: Bool?
}
