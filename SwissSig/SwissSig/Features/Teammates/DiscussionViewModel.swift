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
    /// The message being answered, if any. Cleared once the reply is sent.
    @Published var replyingTo: HackathonPost?
    @Published var errorMessage: String?

    /// Stops automatic paging after a failure, so a rate-limited API is never answered with
    /// more requests. Same discipline as every other paged list in this feature.
    @Published private(set) var pagingHalted = false

    private var apiClient: APIClient?
    private var externalId: String?
    private var page = 1
    private let pageSize = 30
    private var hasMorePages = true
    /// Seconds between checks for new messages while the room is open. Fast enough that a
    /// conversation feels live, slow enough to sit well inside the endpoint's own ceiling
    /// of one read every two seconds.
    private let pollInterval: UInt64 = 5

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
                body: AddPostRequest(body: body, replyToId: replyingTo?.id)
            )
            // Appended, not inserted: the room runs oldest to newest, so a new message
            // belongs at the bottom where the reader is already looking.
            posts.append(response.post)
            draft = ""
            replyingTo = nil
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't send that."
        }

        isPosting = false
    }

    /// Watches for messages from other people while the room is on screen.
    ///
    /// This is the app's only repeating request, so it is deliberately hemmed in. It runs
    /// only while this task is alive — the view starts it in a `.task`, so closing the sheet
    /// cancels it — and the caller stops it when the app leaves the foreground. Failures
    /// back off rather than retrying at the same rate, because the lesson from the paging
    /// incident is that a loop which answers every failure with another request is how a
    /// client takes its own backend down.
    ///
    /// Server-sent events would be tighter than polling, but they need a connection per
    /// open room held on a 908Mi box and the streaming to survive Caddy — a bigger change
    /// than this problem warrants today.
    func watchForNewMessages() async {
        var backoff: UInt64 = 0

        while !Task.isCancelled {
            // Base cadence, plus whatever backoff consecutive failures have earned.
            let delay = pollInterval + backoff
            try? await Task.sleep(for: .seconds(delay))
            if Task.isCancelled { return }

            // Never overlap a poll with a load the reader triggered.
            guard !isLoading, !isPosting else { continue }

            let arrived = await fetchNewest()
            backoff = arrived ? 0 : min(backoff == 0 ? 5 : backoff * 2, 60)
        }
    }

    /// Fetches the newest page and appends anything not already held.
    ///
    /// Separate from `loadNextPage`, which prepends older pages at the top. New messages
    /// belong at the bottom, where the reader is looking.
    ///
    /// - Returns: whether the request succeeded, which is what the caller's backoff reads.
    @discardableResult
    private func fetchNewest() async -> Bool {
        guard let apiClient, let externalId else { return false }

        do {
            let response: DiscussionListResponseDTO = try await apiClient.send(
                .discussion(externalId: externalId, page: 1, pageSize: pageSize)
            )

            let known = Set(posts.map(\.id))
            let fresh = response.posts.filter { !known.contains($0.id) }
            if !fresh.isEmpty {
                // The server's page is newest-first; reversed, these are the messages that
                // arrived since the last look, in the order they were written.
                posts.append(contentsOf: fresh.reversed())
            }
            return true
        } catch {
            // Silent. A failed background poll must not put an error banner over a room the
            // reader is happily reading; the next attempt simply waits longer.
            return false
        }
    }

    /// Pages backwards until the quoted message is in hand, so a quote can be jumped to
    /// even when it was written before anything currently loaded.
    ///
    /// Bypasses `pagingHalted` on purpose: that flag exists to stop an *automatic* sentinel
    /// retrying into a rate limit, and this is a reader tapping a thing and expecting it to
    /// happen. Bounded anyway, so a quote of something long gone gives up rather than
    /// walking the whole history.
    ///
    /// - Returns: whether the message was found.
    func loadUntilVisible(_ postId: String, maxPages: Int = 5) async -> Bool {
        if posts.contains(where: { $0.id == postId }) { return true }

        var attempts = 0
        while attempts < maxPages, hasMorePages, !Task.isCancelled {
            attempts += 1
            await loadNextPage()
            if posts.contains(where: { $0.id == postId }) { return true }
        }

        return false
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
