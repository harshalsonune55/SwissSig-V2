import Foundation
import Combine

@MainActor
final class HackathonsViewModel: ObservableObject {
    /// Regrouped on every change, so `featured` and `sections` cannot drift out of step
    /// with the listings they were derived from.
    @Published private(set) var hackathons: [Hackathon] = [] {
        didSet { rebuildSections() }
    }
    /// The listings given the large treatment at the top of the tab.
    @Published private(set) var featured: [Hackathon] = []
    /// Everything else, grouped by how urgent it is. Rebuilt whenever `hackathons` moves
    /// rather than computed in the view's body, which would re-derive the whole grouping on
    /// every scroll frame.
    @Published private(set) var sections: [HackathonSection] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    /// Set when the listings service could be reached only partially.
    @Published private(set) var isDegraded = false

    private var apiClient: APIClient?
    private var store: UserDefaultsStore?

    /// Liked listings, seeded from disk so the heart survives relaunching.
    ///
    /// `@Published` matters: without it a like was written to the store but published no
    /// change, so the heart never filled and the toolbar count never moved. The state was
    /// correct and completely invisible.
    @Published private var likedIDs: Set<String> = []
    private var page = 1
    private let pageSize = 40
    private var hasMorePages = true
    private var didLoadInitial = false

    /// Theme chips shown after the fixed three. Enough to be useful, few enough that the
    /// row still reads as a shortcut rather than a taxonomy.
    private let themeChipCount = 6
    /// How many listings the feature carousel holds. Small on purpose — see `rebuildSections`.
    private let featuredCount = 5

    /// The chip row above the carousel, and which one is active.
    @Published private(set) var categories: [HackathonCategory] = [.all, .online, .inPerson]
    @Published private(set) var selectedCategory: HackathonCategory = .all

    func select(_ category: HackathonCategory) {
        guard category != selectedCategory else { return }
        selectedCategory = category
        rebuildSections()
    }

    var showsErrorState: Bool {
        hackathons.isEmpty && !isLoading && errorMessage != nil
    }

    var showsEmptyState: Bool {
        hackathons.isEmpty && !isLoading && errorMessage == nil && didLoadInitial
    }

    func configure(apiClient: APIClient, store: UserDefaultsStore) {
        self.apiClient = apiClient
        self.store = store

        if likedIDs.isEmpty {
            likedIDs = Set(store.likedHackathonIDs)
        }
    }

    /// Everything the reader has liked, so they can get back to it.
    ///
    /// Read from the store rather than from listings seen this session — otherwise a like
    /// vanishes on relaunch until the reader scrolls past that hackathon again.
    var liked: [Hackathon] {
        store?.likedHackathons ?? []
    }

    var likedCount: Int { likedIDs.count }

    func isLiked(_ hackathon: Hackathon) -> Bool {
        likedIDs.contains(hackathon.id)
    }

    /// Toggles the heart and writes it straight through to the store.
    ///
    /// Local only — there is no server-side notion of a liked hackathon, and inventing an
    /// endpoint that pretends otherwise would be worse than saying so. Saved articles and
    /// clips *do* round-trip to the backend; this deliberately does not.
    func toggleLike(_ hackathon: Hackathon) {
        if likedIDs.contains(hackathon.id) {
            likedIDs.remove(hackathon.id)
            store?.likedHackathons.removeAll { $0.id == hackathon.id }
        } else {
            likedIDs.insert(hackathon.id)
            // The listing itself is stored, not just its id, so the Liked tab has something
            // to draw without the hackathons tab having loaded first.
            store?.likedHackathons.insert(hackathon, at: 0)
        }
    }

    /// Drops a like without the chance of re-adding one. The liked list deletes by row, and
    /// a toggle there would put a listing back if the same row were reported twice.
    func unlike(_ hackathon: Hackathon) {
        guard likedIDs.contains(hackathon.id) else { return }
        likedIDs.remove(hackathon.id)
        store?.likedHackathons.removeAll { $0.id == hackathon.id }
    }

    /// Removes whole rows of the liked list, resolved against `liked` so the offsets mean
    /// what the list showed.
    func unlikeLiked(at offsets: IndexSet) {
        let current = liked
        for offset in offsets where current.indices.contains(offset) {
            unlike(current[offset])
        }
    }

    func loadInitialIfNeeded() async {
        guard !didLoadInitial else { return }
        didLoadInitial = true
        await loadNextPage()
    }

    /// Fills the list with fixed listings and stops it fetching, so the layout can be
    /// rendered in a SwiftUI preview without a signed-in session behind it.
    func seed(_ hackathons: [Hackathon]) {
        self.hackathons = hackathons
        // `liked` reads back from `allKnown`, so a seeded model has to fill it too or the
        // liked list is empty however many hearts the preview shows filled.
        allKnown = hackathons
        didLoadInitial = true
        hasMorePages = false
    }

    func refresh() async {
        page = 1
        hasMorePages = true
        pagingHalted = false
        errorMessage = nil
        isDegraded = false
        hackathons = []
        await loadNextPage()
    }



    /// How many people have said they're ready to team up, per hackathon.
    ///
    /// Fetched for a whole page in one request rather than one per card — the same batching
    /// `commentCounts` established. Hackathons nobody has joined are absent from the
    /// server's response, so a missing key reads as zero.
    @Published private(set) var readyCounts: [String: Int] = [:]

    func readyCount(for hackathon: Hackathon) -> Int {
        readyCounts[hackathon.id] ?? 0
    }

    /// Takes an authoritative count from the roster sheet, which polls while it is open and
    /// therefore knows better than the batch fetched when the page loaded.
    func setReadyCount(_ count: Int, for hackathon: Hackathon) {
        readyCounts[hackathon.id] = count
    }

    /// Whether there is anything left to fetch, so the view can tell "still loading" from
    /// "that's all of them".
    var canLoadMore: Bool { hasMorePages }

    /// Stops *automatic* paging until the reader asks for more by hand.
    ///
    /// Without this the load-more sentinel turned a single failed request into an unbounded
    /// retry loop: the request failed, nothing recorded that it had, the sentinel was
    /// rebuilt and asked again immediately. In production that loop issued 1,396 requests
    /// for the same page in 16 minutes and exhausted the API's rate limit, which took the
    /// news feed down with it — the app denying service to its own backend.
    @Published private(set) var pagingHalted = false

    /// Called when the bottom of the scroll comes into view. Silently does nothing once
    /// paging has halted, so an eager sentinel cannot hammer the API.
    func loadMore() async {
        guard !pagingHalted else { return }
        await loadNextPage()
    }

    /// The reader explicitly asking for more after a failure.
    func retryPaging() async {
        pagingHalted = false
        await loadNextPage()
    }

    /// Splits the listings into the featured carousel and the sections beneath it.
    ///
    /// The aggregator has already ordered the page by prominence — open listings first,
    /// busiest first within each source, then interleaved so no single site dominates — so
    /// "mainstream" is just the top of that order, with the added requirement of artwork,
    /// since a feature card is mostly picture.
    private func rebuildSections() {
        let visible = hackathons.filter { selectedCategory.matches($0) }

        // Themes are ranked by how many listings carry them, so the chip row leads with
        // what this page actually contains rather than a fixed vocabulary. Rebuilt from
        // the unfiltered list, or selecting a chip would remove every other chip.
        var counts: [String: Int] = [:]
        for hackathon in hackathons {
            for theme in hackathon.themes where !theme.isEmpty {
                counts[theme, default: 0] += 1
            }
        }
        let topThemes = counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(themeChipCount)
            .map { HackathonCategory.theme($0.key) }
        categories = [.all, .online, .inPerson] + topThemes

        // A curated few, not the whole catalogue.
        //
        // This used to be *every* illustrated listing, which made the hero area effectively
        // endless — and since the sections below carry everything anyway, the same hackathon
        // appeared twice within a screen of itself. Five taken off the top of the existing
        // ranking keeps the carousel feeling chosen; the sections remain the full list.
        var chosen: [Hackathon] = []
        var seen = Set<String>()
        for hackathon in visible where hackathon.thumbnailURL != nil {
            guard seen.insert(hackathon.id).inserted else { continue }
            chosen.append(hackathon)
            if chosen.count == featuredCount { break }
        }
        // A filter matching few or no illustrated listings still gets a carousel rather than
        // a hole where one should be. Topped up in rank order, never with a duplicate.
        if chosen.count < featuredCount {
            for hackathon in visible where !seen.contains(hackathon.id) {
                seen.insert(hackathon.id)
                chosen.append(hackathon)
                if chosen.count == featuredCount { break }
            }
        }
        featured = chosen

        // The sections now carry everything, the carousel included. Excluding the featured
        // listings was right when there were five of them; with the whole catalogue up
        // there it would leave the sections empty.
        sections = [Hackathon.Timeline.closingSoon, .openNow, .upcoming].compactMap { timeline in
            let matching = visible.filter { $0.timeline == timeline }
            guard !matching.isEmpty else { return nil }
            return HackathonSection(timeline: timeline, hackathons: matching)
        }
    }

    /// Badges a freshly loaded page with how many people are ready for each listing.
    ///
    /// Deliberately non-fatal and silent: a badge is decoration, and a failure here must
    /// never surface as an error over a page of hackathons that loaded perfectly well — nor
    /// halt paging, which is the mistake that once took the whole tab down.
    private func loadReadyCounts(for hackathons: [Hackathon]) async {
        guard let apiClient, !hackathons.isEmpty else { return }

        do {
            let response: ReadyCountsResponseDTO = try await apiClient.send(
                .readyCounts,
                body: ReadyCountsRequest(externalIds: hackathons.map(\.id))
            )
            readyCounts.merge(response.counts) { _, new in new }
        } catch {
            // Left as it was; the cards simply show no badge.
        }
    }

    /// Every listing seen this session, decided or not — the deck itself only holds the
    /// undecided ones, so the applied list needs its own record to read back from.
    private var allKnown: [Hackathon] = []

    private func loadNextPage() async {
        guard let apiClient, hasMorePages, !isLoading else { return }
        isLoading = true
        errorMessage = nil

        do {
            let response: HackathonListResponseDTO = try await apiClient.send(
                .hackathons(page: page, pageSize: pageSize)
            )

            isDegraded = response.degraded ?? false
            // Pages can overlap as listings move between states, so an event already on
            // the list is skipped rather than shown twice.
            let onDeck = Set(hackathons.map(\.id))
            let knownIDs = Set(allKnown.map(\.id))
            allKnown.append(contentsOf: response.hackathons.filter { !knownIDs.contains($0.id) })

            // Pages can overlap as listings move between states, so only duplicates are
            // filtered. Decided listings deliberately stay on the reel.
            let fresh = response.hackathons.filter { !onDeck.contains($0.id) }
            hackathons.append(contentsOf: fresh)

            page += 1
            hasMorePages = response.hasMore ?? !response.hackathons.isEmpty

            await loadReadyCounts(for: fresh)

            // A page that adds nothing new leaves `hackathons.count` unchanged, and the
            // sentinel keys its task on that count — so without halting here, a run of
            // all-duplicate pages would ask again and again for a list that never grows.
            if fresh.isEmpty && hasMorePages { pagingHalted = true }
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load hackathons."
            // The failure is recorded, so the next sentinel pass declines to retry. A
            // rate-limited API must not be answered with more requests.
            pagingHalted = true
        }

        isLoading = false
    }
}
