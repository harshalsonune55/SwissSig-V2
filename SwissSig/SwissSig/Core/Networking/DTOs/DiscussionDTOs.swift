import Foundation

struct DiscussionListResponseDTO: Decodable {
    let posts: [HackathonPost]
    let page: Int
    let pageSize: Int
    let total: Int
    let hasMore: Bool?
}

struct AddPostRequest: Encodable {
    let body: String
    let replyToId: String?
}

struct AddPostResponseDTO: Decodable {
    let post: HackathonPost
}

struct PostCountsRequest: Encodable {
    let externalIds: [String]
}

struct PostCountsResponseDTO: Decodable {
    let counts: [String: Int]
}
