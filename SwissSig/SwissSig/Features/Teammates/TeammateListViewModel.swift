import Foundation
import Combine

/// One hackathon's roster, plus the caller's own presence on it.
@MainActor
final class TeammateListViewModel: ObservableObject {
    @Published private(set) var teammates: [TeammateProfile] = []
    @Published private(set) var isReady = false
    @Published private(set) var isLoading = false
    @Published private(set) var isTogglingReady = false
    /// Set when the server refuses to list someone with an empty profile, so the sheet can
    /// offer the profile editor instead of just an error.
    @Published private(set) var needsProfile = false
    @Published var errorMessage: String?
    /// How many people are on this roster in total, the caller included. The card's pill
    /// reads this so the number on the hackathon matches the sheet that opened from it.
    @Published private(set) var readyTotal = 0

    /// Stops automatic paging after a failure. Copied from HackathonsViewModel, where its
    /// absence once turned one failed request into 1,396 in sixteen minutes and exhausted
    /// the API's rate limit. Every paged list in this feature carries it.
    @Published private(set) var pagingHalted = false

    private var apiClient: APIClient?
    private var externalId: String?
    private var page = 1
    private let pageSize = 20
    /// Matches the discussion room's cadence, and sits well inside the endpoint's own
    /// ceiling of one read every two seconds.
    private let pollInterval: UInt64 = 5
    private var hasMorePages = true

    var isEmpty: Bool { teammates.isEmpty && !isLoading && errorMessage == nil }
    var canLoadMore: Bool { hasMorePages }

    func configure(apiClient: APIClient, externalId: String) {
        // Re-used as the sheet is opened on different hackathons, so a change of subject
        // clears everything rather than appending one roster onto another.
        guard self.externalId != externalId else {
            self.apiClient = apiClient
            return
        }

        self.apiClient = apiClient
        self.externalId = externalId
        teammates = []
        page = 1
        hasMorePages = true
        pagingHalted = false
        errorMessage = nil
        needsProfile = false
    }

    /// Refreshes the roster while the sheet is open.
    ///
    /// Unlike the discussion room this is polled rather than pushed: nothing on the server
    /// broadcasts "somebody joined a roster", and adding an event for it would mean a topic
    /// per hackathon that almost never fires. A five-second read while one sheet is open is
    /// the cheaper answer.
    ///
    /// Bounded the same way everything else here is — it lives inside the caller's task, so
    /// closing the sheet cancels it, it never overlaps a load the reader triggered, and
    /// failures back off rather than retrying at the same rate.
    func watchRoster() async {
        var backoff: UInt64 = 0

        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(pollInterval + backoff))
            if Task.isCancelled { return }
            guard !isLoading, !isTogglingReady else { continue }

            let ok = await refreshQuietly()
            backoff = ok ? 0 : min(backoff == 0 ? 5 : backoff * 2, 60)
        }
    }

    /// A refresh with no spinner and no error banner — a background poll must not put one
    /// over a roster the reader is happily reading.
    @discardableResult
    private func refreshQuietly() async -> Bool {
        guard let apiClient, let externalId else { return false }

        do {
            let response: TeammateListResponseDTO = try await apiClient.send(
                .teammates(externalId: externalId, page: 1, pageSize: pageSize)
            )
            isReady = response.isReady
            // Replaced rather than merged: people leave a roster as well as join it, and a
            // merge would keep showing whoever had gone.
            teammates = response.teammates
            updateTotal(from: response)
            return true
        } catch {
            return false
        }
    }

    /// The roster excludes the caller, so the card's count has to add them back.
    private func updateTotal(from response: TeammateListResponseDTO) {
        readyTotal = response.total + (response.isReady ? 1 : 0)
    }

    func loadIfNeeded() async {
        guard teammates.isEmpty, !isLoading else { return }
        await loadNextPage()
    }

    func refresh() async {
        page = 1
        hasMorePages = true
        pagingHalted = false
        errorMessage = nil
        teammates = []
        await loadNextPage()
    }

    func loadMore() async {
        guard !pagingHalted else { return }
        await loadNextPage()
    }

    func retryPaging() async {
        pagingHalted = false
        await loadNextPage()
    }

    /// Joining and leaving the roster. Optimistic, because a toggle that waits on a round
    /// trip to move reads as a broken switch.
    func toggleReady(note: String? = nil) async {
        guard let apiClient, let externalId, !isTogglingReady else { return }

        let wasReady = isReady
        isTogglingReady = true
        errorMessage = nil
        needsProfile = false
        isReady.toggle()
        readyTotal = max(0, readyTotal + (wasReady ? -1 : 1))

        do {
            if wasReady {
                try await apiClient.sendNoContent(.unmarkReady(externalId: externalId))
            } else {
                let _: MarkReadyResponseDTO = try await apiClient.send(
                    .markReady(externalId: externalId),
                    body: MarkReadyRequest(note: note)
                )
            }
        } catch {
            isReady = wasReady
            readyTotal = max(0, readyTotal + (wasReady ? 1 : -1))
            // The server refuses an empty profile with a 409, which maps to `.validation`.
            // That is a prompt to go and fill one in, not a failure to report as one.
            if case .validation(let message, _) = error as? APIError ?? .decoding,
               message.localizedCaseInsensitiveContains("profile") {
                needsProfile = true
            }
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't update that."
        }

        isTogglingReady = false
    }

    private func loadNextPage() async {
        guard let apiClient, let externalId, hasMorePages, !isLoading else { return }
        isLoading = true
        errorMessage = nil

        do {
            let response: TeammateListResponseDTO = try await apiClient.send(
                .teammates(externalId: externalId, page: page, pageSize: pageSize)
            )

            isReady = response.isReady
            updateTotal(from: response)
            // Pages can shift under a live roster as people join, so anything already held
            // is skipped rather than shown twice.
            let known = Set(teammates.map(\.id))
            let fresh = response.teammates.filter { !known.contains($0.id) }
            teammates.append(contentsOf: fresh)

            page += 1
            hasMorePages = response.hasMore ?? !response.teammates.isEmpty
            if fresh.isEmpty && hasMorePages { pagingHalted = true }
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load who's ready."
            pagingHalted = true
        }

        isLoading = false
    }
}
