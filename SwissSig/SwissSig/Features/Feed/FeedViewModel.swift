import Foundation
import Combine

@MainActor
final class FeedViewModel: ObservableObject {
    @Published private(set) var articles: [Article] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var selectedCategory: NewsCategory = NewsCategory.all[0]
    /// Set when the backend served what it could but a provider was unavailable, so an
    /// exhausted feed can say why instead of claiming the reader is up to date.
    @Published private(set) var isDegraded = false
    /// A reader-initiated pull for the latest news, as opposed to the background refill
    /// `isLoading` covers. Only this one is worth showing a spinner for.
    @Published private(set) var isRefreshing = false

    private var apiClient: APIClient?
    private var cache: SavedArticlesCache?
    private var store: UserDefaultsStore?
    private var activityLog: ActivityLog?
    private var page = 1
    private let pageSize = 20
    private(set) var hasMorePages = true
    private var didLoadInitial = false

    /// Every article the reader has actually been shown, so nothing is served twice.
    /// Seeded from disk at configure time so the guarantee survives app restarts.
    private var seenIDs: Set<String> = []
    private var seenOrder: [String] = []

    /// IDs sitting in the deck but not yet put in front of the reader. Tracked separately
    /// from `seenIDs` because a story is only "seen" once it reaches the top of the stack —
    /// marking a whole fetched page as seen on arrival silently burned every article the
    /// reader never got to.
    private var deckIDs: Set<String> = []

    /// Keep the deck topped up: refill as soon as it drops below this.
    private let refillThreshold = 6
    /// A page can come back entirely full of already-seen stories, so a refill walks
    /// forward through pages looking for new material rather than giving up on the first
    /// thin page. Bounded so one refill cannot loop indefinitely.
    private let maxPagesPerRefill = 6

    /// When a topic's own pages run dry the feed rotates through the remaining topics
    /// rather than dead-ending, which is what keeps scrolling continuous.
    private var rotationOffset = 0

    /// A refill asked for while a load was already running. Without this the request was
    /// dropped on the floor and the deck could drain to empty with no fetch in flight.
    private var refillRequested = false

    /// Set while a pull-to-refresh is in flight: the next page that comes back replaces the
    /// deck instead of extending it.
    private var isReplacingDeck = false

    /// "All caught up" is only honest when the feed genuinely ran out. A failed request
    /// must not masquerade as having read everything.
    var showsEmptyState: Bool {
        articles.isEmpty && !isLoading && !hasMorePages && errorMessage == nil
    }

    /// The feed could not be loaded at all, as opposed to being exhausted.
    var showsErrorState: Bool {
        articles.isEmpty && !isLoading && errorMessage != nil
    }

    /// Explains an exhausted feed. When a provider was down the reader has not actually
    /// read everything, and telling them they have is misleading.
    var emptyStateMessage: String {
        isDegraded
            ? "Some news sources couldn't be reached. Pull to try again in a moment."
            : "Check back later for more headlines."
    }

    func configure(apiClient: APIClient, cache: SavedArticlesCache, store: UserDefaultsStore, activityLog: ActivityLog) {
        self.apiClient = apiClient
        self.cache = cache
        self.store = store
        self.activityLog = activityLog

        if seenOrder.isEmpty {
            seenOrder = store.seenArticleIDs
            seenIDs = Set(seenOrder)
        }

        // "Local" is meaningless until a country is known, so it is only offered once one is.
        availableCategories = NewsCategory.available(hasCountry: store.countryCode != nil)
    }

    @Published private(set) var availableCategories: [NewsCategory] = NewsCategory.available(hasCountry: false)

    func loadInitialIfNeeded() async {
        guard !didLoadInitial else { return }
        didLoadInitial = true
        await loadNextPage()
    }

    func refresh() async {
        page = 1
        hasMorePages = true
        rotationOffset = 0
        errorMessage = nil
        isDegraded = false
        articles = []
        deckIDs = []
        await loadNextPage()
    }

    /// Pulling a card down asks for the latest news.
    ///
    /// Unlike `refresh` this never empties the screen: the cards the reader was looking at
    /// stay put until replacements have actually arrived, so a slow network shows a spinner
    /// over the existing deck rather than a blank stack. If nothing new comes back the old
    /// deck is left exactly as it was — a refresh that found nothing must not cost the
    /// reader the stories they already had.
    func pullToRefresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer {
            isRefreshing = false
            isReplacingDeck = false
        }

        // A background refill may already be in flight, and `loadNextPage` refuses to run
        // twice at once. The pull is the reader's explicit instruction, so it waits for
        // that load to land rather than being silently dropped — but not indefinitely,
        // because a stalled request must not leave the spinner turning forever.
        var waited = 0
        while isLoading && waited < 20 {
            try? await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
        guard !isLoading else { return }

        page = 1
        rotationOffset = 0
        hasMorePages = true
        errorMessage = nil
        isDegraded = false
        isReplacingDeck = true
        await loadNextPage()
    }

    func selectCategory(_ category: NewsCategory) async {
        guard category != selectedCategory else { return }
        selectedCategory = category
        await refresh()
    }

    func swipe(_ article: Article, direction: SwipeDirection) {
        consume(article)
        cache?.insert(article, direction: direction)
        activityLog?.record()

        let client = apiClient
        Task {
            guard let client else { return }
            do {
                let endpoint: APIEndpoint = direction == .like ? .likeArticle : .dislikeArticle
                let _: SaveArticleResponseDTO = try await client.send(endpoint, body: SaveArticleRequest(article: article))
            } catch {
                // Non-fatal: the local cache already reflects the swipe. Swiping isn't
                // undoable in v1, so we don't roll back the optimistic update on failure.
            }
        }
    }

    func skip(_ article: Article) {
        consume(article)
        activityLog?.record()
    }

    /// Saves a story without taking it off the deck.
    ///
    /// Swiping right means "save *and* move on"; a double tap means "save this", and
    /// pulling the card away from someone who is still reading it would be the wrong
    /// answer to that. Deliberately not routed through `consume` for the same reason.
    func saveInPlace(_ article: Article) {
        guard !(cache?.liked.contains { $0.id == article.id } ?? false) else { return }

        cache?.insert(article, direction: .like)
        activityLog?.record()

        let client = apiClient
        Task {
            guard let client else { return }
            // Non-fatal in exactly the way a swipe is: the local cache already reflects it.
            let _: SaveArticleResponseDTO? = try? await client.send(
                .likeArticle,
                body: SaveArticleRequest(article: article)
            )
        }
    }

    /// Pulls a card whose photo could not be fetched. Deliberately not routed through
    /// `consume`: the reader did not act on this story, so it must not count towards their
    /// activity streak. It is still banked as seen so a later page cannot surface it again.
    func discardUnavailableImage(_ article: Article) {
        guard articles.contains(where: { $0.id == article.id }) else { return }
        articles.removeAll { $0.id == article.id }
        deckIDs.remove(article.id)
        markSeen([article])
        markTopCardSeen()
        refillIfNeeded()
    }

    /// Removes a card the reader has dealt with, banks it as seen, and marks whatever is
    /// now on top as seen too — that card is on screen from this moment on.
    private func consume(_ article: Article) {
        articles.removeAll { $0.id == article.id }
        deckIDs.remove(article.id)
        markSeen([article])
        markTopCardSeen()
        refillIfNeeded()
    }

    /// The card at the front of the deck is visible, so it counts as shown even if the
    /// reader closes the app without acting on it.
    func markTopCardSeen() {
        guard let top = articles.first else { return }
        guard !seenIDs.contains(top.id) else { return }
        markSeen([top])
    }

    private func refillIfNeeded() {
        guard articles.count < refillThreshold, hasMorePages else { return }
        guard !isLoading else {
            // A load is already running; make sure another one follows it.
            refillRequested = true
            return
        }
        Task { await loadNextPage() }
    }

    private func loadNextPage() async {
        guard let apiClient, hasMorePages, !isLoading else { return }
        isLoading = true
        errorMessage = nil

        var collected: [Article] = []
        var attempts = 0
        var exhausted = false

        while collected.isEmpty && attempts < maxPagesPerRefill && !exhausted {
            attempts += 1

            do {
                let endpoint = APIEndpoint.newsFeed(
                    page: page,
                    pageSize: pageSize,
                    topic: topicForCurrentRotation,
                    country: store?.countryCode,
                    language: store?.languageCode
                )
                let response: NewsFeedResponseDTO = try await apiClient.send(endpoint)

                isDegraded = response.degraded ?? false
                collected.append(contentsOf: response.articles.filter(isUnseen).filter(hasImage))
                page += 1

                if response.articles.isEmpty || response.hasMore == false {
                    // This topic is read out. Move to the next one in the rotation and
                    // start its pages from the top; only running out of topics ends the feed.
                    if !advanceRotation() {
                        exhausted = true
                    }
                }
            } catch {
                errorMessage = (error as? APIError)?.errorDescription ?? "Something went wrong."
                // A failure is not an ending. Keep paging available so a retry — or the
                // next refill — can pick up where this left off.
                hasMorePages = true
                isLoading = false
                return
            }
        }

        if !collected.isEmpty {
            if isReplacingDeck {
                // The reader pulled these away deliberately, so bank them as seen — leaving
                // them unseen would let the very next refill deal the same stories back.
                // Done only now that replacements exist, never on the way out.
                markSeen(articles)
                articles = collected
                deckIDs = Set(collected.map(\.id))
                isReplacingDeck = false
            } else {
                for article in collected { deckIDs.insert(article.id) }
                articles.append(contentsOf: collected)
            }
            markTopCardSeen()
        } else if exhausted {
            // Every topic reported itself finished and nothing new came back. This is the
            // one case where the feed has genuinely ended.
            hasMorePages = false
        }

        isLoading = false

        // A refill that arrived mid-load, or a deck still below the threshold because this
        // page was thin, gets another pass rather than stalling with an empty stack.
        if refillRequested || (articles.count < refillThreshold && !collected.isEmpty) {
            refillRequested = false
            refillIfNeeded()
        }
    }

    /// Topics the feed cycles through once the selected one runs out of pages.
    private var topicForCurrentRotation: String {
        guard rotationOffset > 0 else { return selectedCategory.topic }
        let pool = availableCategories
        guard let selectedIndex = pool.firstIndex(of: selectedCategory) else { return selectedCategory.topic }
        return pool[(selectedIndex + rotationOffset) % pool.count].topic
    }

    /// Returns false once every topic has been tried, which is the only case where the
    /// feed legitimately ends.
    private func advanceRotation() -> Bool {
        guard rotationOffset < availableCategories.count - 1 else { return false }
        rotationOffset += 1
        page = 1
        return true
    }

    /// Cards are image-led, so a story with no photo never enters the deck. The backend
    /// filters these too; this guards against an older server build still serving them.
    private func hasImage(_ article: Article) -> Bool {
        article.imageURL != nil
    }

    private func isUnseen(_ article: Article) -> Bool {
        guard !seenIDs.contains(article.id) else { return false }
        guard !deckIDs.contains(article.id) else { return false }
        guard !(cache?.allSwipedIDs.contains(article.id) ?? false) else { return false }
        return true
    }

    private func markSeen(_ newArticles: [Article]) {
        for article in newArticles where !seenIDs.contains(article.id) {
            seenIDs.insert(article.id)
            seenOrder.append(article.id)
        }
        store?.seenArticleIDs = seenOrder
        // Mirror the store's trimming so the in-memory set can't drift larger than what
        // was actually persisted.
        seenOrder = store?.seenArticleIDs ?? seenOrder
        seenIDs = Set(seenOrder)
    }
}
