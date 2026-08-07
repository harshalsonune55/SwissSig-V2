import Foundation

struct Article: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let description: String?
    let url: String
    let urlToImage: String?
    let sourceName: String?
    let author: String?
    let publishedAt: String
    var savedAt: String?

    var imageURL: URL? {
        guard let urlToImage else { return nil }
        return URL(string: urlToImage)
    }

    var articleURL: URL? {
        URL(string: url)
    }
}
