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
    let replyToId: String?
    /// Sent so a notification can name the story. The server has no articles table to look
    /// it up in — stories live in publishers' feeds, not in our database.
    let subjectTitle: String?
}

struct LikeCommentRequest: Encodable {
    let subjectTitle: String?
}

struct CommentLikeResponseDTO: Decodable {
    let likeCount: Int
    let isLiked: Bool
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
