import Foundation
import Combine

@MainActor
final class SavedArticlesCache: ObservableObject {
    @Published private(set) var liked: [Article] = []
    @Published private(set) var disliked: [Article] = []

    static let capLiked = 250
    static let capDisliked = 30

    private let fileURL: URL

    init(fileName: String = "saved_articles_cache.json") {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        self.fileURL = (documents ?? FileManager.default.temporaryDirectory).appendingPathComponent(fileName)
        load()
    }

    var allSwipedIDs: Set<String> {
        Set(liked.map(\.id)).union(disliked.map(\.id))
    }

    func insert(_ article: Article, direction: SwipeDirection) {
        switch direction {
        case .like:
            liked.removeAll { $0.id == article.id }
            liked.insert(article, at: 0)
            trim(&liked, to: Self.capLiked)
        case .dislike:
            disliked.removeAll { $0.id == article.id }
            disliked.insert(article, at: 0)
            trim(&disliked, to: Self.capDisliked)
        }
        persist()
    }

    func replace(direction: SwipeDirection, with articles: [Article]) {
        switch direction {
        case .like:
            liked = articles
        case .dislike:
            disliked = articles
        }
        persist()
    }

    func remove(direction: SwipeDirection, externalId: String) {
        switch direction {
        case .like:
            liked.removeAll { $0.id == externalId }
        case .dislike:
            disliked.removeAll { $0.id == externalId }
        }
        persist()
    }

    func clearAll() {
        liked = []
        disliked = []
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func trim(_ articles: inout [Article], to cap: Int) {
        if articles.count > cap {
            articles.removeLast(articles.count - cap)
        }
    }

    private func persist() {
        let snapshot = Snapshot(liked: liked, disliked: disliked)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        liked = snapshot.liked
        disliked = snapshot.disliked
    }

    private struct Snapshot: Codable {
        let liked: [Article]
        let disliked: [Article]
    }
}
