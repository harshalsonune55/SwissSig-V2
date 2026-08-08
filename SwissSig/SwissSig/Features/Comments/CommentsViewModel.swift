import Foundation
import Combine

@MainActor
final class CommentsViewModel: ObservableObject {
    @Published private(set) var comments: [Comment] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isPosting = false
    @Published var draft = ""
    /// The comment being answered, if any.
    @Published var replyingTo: Comment?
    @Published var errorMessage: String?

    private var apiClient: APIClient?
    private var externalId: String?
    /// Carried so notifications raised by a like or a reply can name the story.
    private var subject: String?
    private var page = 1
    private let pageSize = 30
    private var hasMorePages = true

    var canPost: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isPosting
    }

    var isEmpty: Bool {
        comments.isEmpty && !isLoading && errorMessage == nil
    }

    func configure(apiClient: APIClient, externalId: String, subject: String? = nil) {
        self.subject = subject
        // Re-used across stories as the sheet is opened on different cards, so a change of
        // subject clears everything rather than appending one thread onto another.
        guard self.externalId != externalId else {
            self.apiClient = apiClient
            return
        }

        self.apiClient = apiClient
        self.externalId = externalId
        comments = []
        page = 1
        hasMorePages = true
        errorMessage = nil
        draft = ""
    }

    func loadIfNeeded() async {
        guard comments.isEmpty, !isLoading else { return }
        await loadNextPage()
    }

    func loadMoreIfNeeded(current: Comment) async {
        guard let last = comments.last, last.id == current.id else { return }
        await loadNextPage()
    }

    func post() async {
        guard let apiClient, let externalId, canPost else { return }

        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        isPosting = true
        errorMessage = nil

        do {
            let response: AddCommentResponseDTO = try await apiClient.send(
                .addComment(externalId: externalId),
                body: AddCommentRequest(body: body, replyToId: replyingTo?.id, subjectTitle: subject)
            )
            // Newest first, matching the server's ordering, so the reader sees their own
            // comment where they will next look for it.
            comments.insert(response.comment, at: 0)
            draft = ""
            replyingTo = nil
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't post that comment."
        }

        isPosting = false
    }

    /// Likes or unlikes, moving the heart before the round trip and putting it back if the
    /// server disagrees — waiting on a request to fill a heart reads as a broken button.
    func toggleLike(_ comment: Comment) async {
        guard let apiClient, let index = comments.firstIndex(where: { $0.id == comment.id }) else { return }

        let wasLiked = comment.isLiked
        let original = comments[index]
        comments[index] = comment.withLike(!wasLiked, count: comment.likeCount + (wasLiked ? -1 : 1))

        do {
            let response: CommentLikeResponseDTO
            if wasLiked {
                response = try await apiClient.send(.unlikeComment(commentId: comment.id))
            } else {
                response = try await apiClient.send(
                    .likeComment(commentId: comment.id),
                    body: LikeCommentRequest(subjectTitle: subject)
                )
            }
            // The server's count is authoritative: other people are liking it too.
            if let current = comments.firstIndex(where: { $0.id == comment.id }) {
                comments[current] = comments[current].withLike(response.isLiked, count: response.likeCount)
            }
        } catch {
            if let current = comments.firstIndex(where: { $0.id == comment.id }) {
                comments[current] = original
            }
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't do that."
        }
    }

    func delete(_ comment: Comment) async {
        guard let apiClient, comment.isMine else { return }

        // Removed straight away and put back if the server disagrees: waiting on a round
        // trip to make a row disappear reads as a broken button.
        let index = comments.firstIndex(of: comment)
        comments.removeAll { $0.id == comment.id }

        do {
            try await apiClient.sendNoContent(.deleteComment(commentId: comment.id))
        } catch {
            if let index { comments.insert(comment, at: min(index, comments.count)) }
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't delete that comment."
        }
    }

    private func loadNextPage() async {
        guard let apiClient, let externalId, hasMorePages, !isLoading else { return }
        isLoading = true
        errorMessage = nil

        do {
            let response: CommentListResponseDTO = try await apiClient.send(
                .comments(externalId: externalId, page: page, pageSize: pageSize)
            )

            let known = Set(comments.map(\.id))
            comments.append(contentsOf: response.comments.filter { !known.contains($0.id) })
            page += 1
            hasMorePages = response.hasMore ?? !response.comments.isEmpty
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load comments."
        }

        isLoading = false
    }
}
