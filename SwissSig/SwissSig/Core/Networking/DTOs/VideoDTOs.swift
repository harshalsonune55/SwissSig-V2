import Foundation

struct VideoFeedResponseDTO: Decodable {
    let videos: [NewsVideo]
    let page: Int
    let pageSize: Int
    let totalResults: Int
    let hasMore: Bool?
    /// True when the backend reached only a handful of broadcasters, so a thin rail can be
    /// explained rather than presented as everything there is.
    let degraded: Bool?
}
