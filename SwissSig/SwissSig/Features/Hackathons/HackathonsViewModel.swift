import Foundation
import Combine

@MainActor
final class HackathonsViewModel: ObservableObject {
    @Published private(set) var hackathons: [Hackathon] = []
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
    private let pageSize = 20
    private var hasMorePages = true
    private var didLoadInitial = false

    /// Fetch the next page once the reader is this many cards from the end.
    private let refillThreshold = 5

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
    var liked: [Hackathon] {
        allKnown.filter { likedIDs.contains($0.id) }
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
        } else {
            likedIDs.insert(hackathon.id)
        }
        store?.likedHackathonIDs = Array(likedIDs)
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
        didLoadInitial = true
        hasMorePages = false
    }

    func refresh() async {
        page = 1
        hasMorePages = true
        errorMessage = nil
        isDegraded = false
        hackathons = []
        await loadNextPage()
    }



    /// Called as the deck advances, so the next batch lands before the reader reaches the
    /// end of the stack rather than after it.
    func loadMoreIfNeeded(reachedIndex index: Int) async {
        guard index >= hackathons.count - refillThreshold else { return }
        await loadNextPage()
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
            hackathons.append(contentsOf: response.hackathons.filter { !onDeck.contains($0.id) })

            page += 1
            hasMorePages = response.hasMore ?? !response.hackathons.isEmpty
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load hackathons."
        }

        isLoading = false
    }
}
