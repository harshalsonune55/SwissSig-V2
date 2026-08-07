import Foundation

struct SaveArticleRequest: Encodable {
    let article: Article
}

struct SaveArticleResponseDTO: Decodable {
    let saved: Bool
    let evicted: [String]
}

struct SavedListResponseDTO: Decodable {
    let articles: [Article]
    let page: Int
    let pageSize: Int
    let total: Int
}
