import Foundation
import Combine

/// One hackathon's shared discussion room.
@MainActor
final class DiscussionViewModel: ObservableObject {
    /// Oldest first, which is the order the room is read in. The server sends newest first
    /// so it can page forward from a known end; the reversal happens here.
    @Published private(set) var posts: [HackathonPost] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isPosting = false
    @Published var draft = ""
    @Published var errorMessage: String?

    /// Stops automatic paging after a failure, so a rate-limited API is never answered with
    /// more requests. Same discipline as every other paged list in this feature.
    @Published private(set) var pagingHalted = false

    private var apiClient: APIClient?
    private var externalId: String?
    private var page = 1
    private let pageSize = 30
    private var hasMorePages = true

    var canPost: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isPosting
    }

    var isEmpty: Bool { posts.isEmpty && !isLoading && errorMessage == nil }
    var canLoadMore: Bool { hasMorePages }

    func configure(apiClient: APIClient, externalId: String) {
        guard self.externalId != externalId else {
            self.apiClient = apiClient
            return
        }

        self.apiClient = apiClient
        self.externalId = externalId
        posts = []
        page = 1
        hasMorePages = true
        pagingHalted = false
        errorMessage = nil
        draft = ""
    }

    func loadIfNeeded() async {
        guard posts.isEmpty, !isLoading else { return }
        await loadNextPage()
    }

    func refresh() async {
        page = 1
        hasMorePages = true
        pagingHalted = false
        errorMessage = nil
        posts = []
        await loadNextPage()
    }

    /// Older messages, fetched when the reader scrolls to the top of the room.
    func loadOlder() async {
        guard !pagingHalted else { return }
        await loadNextPage()
    }

    func retryPaging() async {
        pagingHalted = false
        await loadNextPage()
    }

    func post() async {
        guard let apiClient, let externalId, canPost else { return }

        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        isPosting = true
        errorMessage = nil

        do {
            let response: AddPostResponseDTO = try await apiClient.send(
                .addDiscussionPost(externalId: externalId),
                body: AddPostRequest(body: body)
            )
            // Appended, not inserted: the room runs oldest to newest, so a new message
            // belongs at the bottom where the reader is already looking.
            posts.append(response.post)
            draft = ""
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't send that."
        }

        isPosting = false
    }

    func delete(_ post: HackathonPost) async {
        guard let apiClient, post.isMine else { return }

        let index = posts.firstIndex(of: post)
        posts.removeAll { $0.id == post.id }

        do {
            try await apiClient.sendNoContent(.deleteDiscussionPost(postId: post.id))
        } catch {
            if let index { posts.insert(post, at: min(index, posts.count)) }
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't delete that."
        }
    }

    private func loadNextPage() async {
        guard let apiClient, let externalId, hasMorePages, !isLoading else { return }
        isLoading = true
        errorMessage = nil

        do {
            let response: DiscussionListResponseDTO = try await apiClient.send(
                .discussion(externalId: externalId, page: page, pageSize: pageSize)
            )

            // Offset paging over a live room shifts rows as messages arrive, so anything
            // already held is skipped rather than shown twice.
            let known = Set(posts.map(\.id))
            let fresh = response.posts.filter { !known.contains($0.id) }

            // The server's page is newest-first; reversing it and putting it in front keeps
            // the room in reading order as older pages are pulled in.
            posts.insert(contentsOf: fresh.reversed(), at: 0)

            page += 1
            hasMorePages = response.hasMore ?? !response.posts.isEmpty
            if fresh.isEmpty && hasMorePages { pagingHalted = true }
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load the discussion."
            pagingHalted = true
        }

        isLoading = false
    }
}
