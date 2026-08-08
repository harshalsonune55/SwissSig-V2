import Foundation

struct TeammateListResponseDTO: Decodable {
    let teammates: [TeammateProfile]
    /// Whether the caller is on this roster, answered alongside the roster itself so the
    /// sheet needs one request rather than two to draw.
    let isReady: Bool
    let page: Int
    let pageSize: Int
    let total: Int
    let hasMore: Bool?
}

struct MarkReadyRequest: Encodable {
    let note: String?
}

struct MarkReadyResponseDTO: Decodable {
    let isReady: Bool
}

struct ReadyCountsRequest: Encodable {
    let externalIds: [String]
}

/// Hackathons nobody has joined are simply absent from `counts` — the server groups over
/// existing rows — so callers must read a missing key as zero.
struct ReadyCountsResponseDTO: Decodable {
    let counts: [String: Int]
}
