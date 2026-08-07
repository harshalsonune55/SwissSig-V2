import Foundation

struct CommentListResponseDTO: Decodable {
    let comments: [Comment]
    let page: Int
    let pageSize: Int
    let total: Int
    let hasMore: Bool?
}

struct AddCommentRequest: Encodable {
    let body: String
}

struct AddCommentResponseDTO: Decodable {
    let comment: Comment
}

struct CommentCountsRequest: Encodable {
    let externalIds: [String]
}

struct CommentCountsResponseDTO: Decodable {
    let counts: [String: Int]
}
