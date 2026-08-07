import Foundation
import Combine

@MainActor
final class VideoFeedViewModel: ObservableObject {
    @Published private(set) var videos: [NewsVideo] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    /// The clip currently filling the screen. Bound to the paging scroll view, and the
    /// only video allowed to play.
    @Published var currentVideoID: String?
    /// Sound is the reader's choice and it sticks for the session — flipping back to muted
    /// on every scroll would be maddening.
    @Published var isMuted = false
    /// Set when the backend reached only a handful of broadcasters.
    @Published private(set) var isDegraded = false

    private var apiClient: APIClient?
    private var cache: SavedArticlesCache?
    private var store: UserDefaultsStore?
    private var activityLog: ActivityLog?

    private var page = 1
    private let pageSize = 12
    private var hasMorePages = true
    private var didLoadInitial = false

    /// Fetch the next page once the reader is this many clips from the end, so the rail
    /// never actually runs out under them.
    private let refillThreshold = 4

    /// Clips already shown, so the rail never replays one — within this scroll, and across
    /// launches. Seeded from disk at configure time, exactly as the article deck does it.
    private var seenIDs: Set<String> = []
    private var seenOrder: [String] = []

    /// A page can come back entirely full of clips the reader has already watched, so a
    /// refill walks forward rather than giving up on the first thin page. Bounded so one
    /// refill cannot loop for ever.
    private let maxPagesPerRefill = 5

    var showsErrorState: Bool {
        videos.isEmpty && !isLoading && errorMessage != nil
    }

    var showsEmptyState: Bool {
        videos.isEmpty && !isLoading && errorMessage == nil && didLoadInitial
    }

    func configure(apiClient: APIClient, cache: SavedArticlesCache, store: UserDefaultsStore, activityLog: ActivityLog) {
        self.apiClient = apiClient
        self.cache = cache
        self.store = store
        self.activityLog = activityLog

        if seenOrder.isEmpty {
            seenOrder = store.seenVideoIDs
            seenIDs = Set(seenOrder)
        }
    }

    /// The clip on screen counts as watched from the moment it arrives there, so it is not
    /// dealt again even if the reader closes the app without scrolling on.
    func markCurrentAsSeen() {
        guard let currentVideoID, !seenIDs.contains(currentVideoID) else { return }
        markSeen([currentVideoID])
    }

    /// Pulls each clip's poster into the shared URL cache before its page is ever built.
    ///
    /// `AsyncImage` only starts fetching when its view appears, which meant the reader
    /// stared at black while a 2 KB thumbnail did DNS, TLS and a round trip. Warming them
    /// here — off the back of the list request that is already in flight — is what makes the
    /// still frame appear more or less immediately.
    private func prefetchPosters(for videos: [NewsVideo]) {
        // Only the ones the reader could plausibly reach in the next few seconds; the rest
        // are warmed as later pages land.
        let urls = videos.prefix(6).flatMap { [$0.lowResPosterURL, $0.portraitPosterURL].compactMap { $0 } }

        for url in urls {
            var request = URLRequest(url: url)
            request.cachePolicy = .returnCacheDataElseLoad
            // Fire and forget: the point is the side effect on URLCache, which is what
            // AsyncImage will hit a moment later.
            Task.detached(priority: .utility) {
                _ = try? await URLSession.shared.data(for: request)
            }
        }
    }

    private func markSeen(_ ids: [String]) {
        for id in ids where !seenIDs.contains(id) {
            seenIDs.insert(id)
            seenOrder.append(id)
        }
        store?.seenVideoIDs = seenOrder
        // Mirror the store's trimming so the in-memory set cannot drift larger than what
        // was actually persisted.
        seenOrder = store?.seenVideoIDs ?? seenOrder
        seenIDs = Set(seenOrder)
    }

    func loadInitialIfNeeded() async {
        guard !didLoadInitial else { return }
        didLoadInitial = true
        await loadNextPage()
    }

    /// Fills the rail with fixed clips and stops it fetching, so the layout can be rendered
    /// in a SwiftUI preview without a signed-in session behind it.
    func seed(_ videos: [NewsVideo]) {
        self.videos = videos
        currentVideoID = videos.first?.id
        didLoadInitial = true
        hasMorePages = false
        prefetchPosters(for: videos)
    }

    func refresh() async {
        page = 1
        hasMorePages = true
        errorMessage = nil
        isDegraded = false
        videos = []
        currentVideoID = nil
        await loadNextPage()
    }

    /// Everything the reader has watched is forgotten, so an exhausted rail can be watched
    /// again rather than dead-ending for good.
    func startOver() async {
        seenIDs = []
        seenOrder = []
        store?.seenVideoIDs = []
        await refresh()
    }

    /// Called as each clip scrolls into view.
    func onAppear(_ video: NewsVideo) {
        guard let index = videos.firstIndex(of: video) else { return }
        if index >= videos.count - refillThreshold {
            Task { await loadNextPage() }
        }
    }

    func isSaved(_ video: NewsVideo) -> Bool {
        cache?.liked.contains { $0.id == video.id } ?? false
    }

    /// Saving a clip files it alongside saved articles, so Liked stays one list rather
    /// than splitting into "things you read" and "things you watched".
    func toggleSaved(_ video: NewsVideo) {
        guard let cache else { return }

        if isSaved(video) {
            cache.remove(direction: .like, externalId: video.id)
            let client = apiClient
            Task {
                try? await client?.sendNoContent(.deleteSaved(direction: .like, externalId: video.id))
            }
            return
        }

        let article = video.asArticle
        cache.insert(article, direction: .like)
        activityLog?.record()

        let client = apiClient
        Task {
            guard let client else { return }
            // Non-fatal: the local cache already reflects the save, exactly as it does for
            // a swiped article.
            let _: SaveArticleResponseDTO? = try? await client.send(.likeArticle, body: SaveArticleRequest(article: article))
        }
    }

    private func loadNextPage() async {
        guard let apiClient, hasMorePages, !isLoading else { return }
        isLoading = true
        errorMessage = nil

        var collected: [NewsVideo] = []
        var attempts = 0

        // Walks forward until it finds clips the reader has not watched. Without this a
        // page made entirely of already-seen Shorts would end the rail even though the
        // catalogue had plenty left.
        while collected.isEmpty && attempts < maxPagesPerRefill && hasMorePages {
            attempts += 1

            do {
                let response: VideoFeedResponseDTO = try await apiClient.send(
                    .videoFeed(page: page, pageSize: pageSize, country: store?.countryCode, language: store?.languageCode)
                )

                isDegraded = response.degraded ?? false

                let onRail = Set(videos.map(\.id))
                collected.append(
                    contentsOf: response.videos.filter { !seenIDs.contains($0.id) && !onRail.contains($0.id) }
                )

                page += 1
                hasMorePages = response.hasMore ?? !response.videos.isEmpty
            } catch {
                errorMessage = (error as? APIError)?.errorDescription ?? "Something went wrong."
                // A failure is not an ending: a retry, or simply scrolling on, can pick up
                // from the same page.
                isLoading = false
                return
            }
        }

        videos.append(contentsOf: collected)
        prefetchPosters(for: collected)

        if currentVideoID == nil {
            currentVideoID = videos.first?.id
            markCurrentAsSeen()
        }

        isLoading = false
    }
}
