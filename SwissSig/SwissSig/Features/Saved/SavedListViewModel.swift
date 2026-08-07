import Foundation
import Combine

@MainActor
final class SavedListViewModel: ObservableObject {
    @Published private(set) var articles: [Article] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    let direction: SwipeDirection

    private var apiClient: APIClient?
    private var cache: SavedArticlesCache?

    init(direction: SwipeDirection) {
        self.direction = direction
    }

    func configure(apiClient: APIClient, cache: SavedArticlesCache) {
        self.apiClient = apiClient
        self.cache = cache
        articles = direction == .like ? cache.liked : cache.disliked
    }

    func load() async {
        guard let apiClient else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let endpoint: APIEndpoint = direction == .like
                ? .likedList(page: 1, pageSize: 50)
                : .dislikedList(page: 1, pageSize: 50)
            let response: SavedListResponseDTO = try await apiClient.send(endpoint)
            articles = response.articles
            cache?.replace(direction: direction, with: response.articles)
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load your saved articles."
        }
    }

    func delete(_ article: Article) {
        articles.removeAll { $0.id == article.id }
        cache?.remove(direction: direction, externalId: article.id)

        let client = apiClient
        let direction = self.direction
        Task {
            guard let client else { return }
            try? await client.sendNoContent(.deleteSaved(direction: direction, externalId: article.id))
        }
    }
}
