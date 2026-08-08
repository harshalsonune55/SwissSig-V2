import Foundation
import Combine

/// The notifications tab, and the badge on the tab bar.
///
/// Reads a real table now. It previously derived rows from connection requests and
/// connections, which worked for those two events and could never stretch to a discussion
/// reply or an approaching deadline — nothing in those tables says "tell this person".
@MainActor
final class NotificationsViewModel: ObservableObject {
    @Published private(set) var items: [AppNotification] = []
    @Published private(set) var isLoading = false
    @Published private(set) var unreadCount = 0
    @Published var errorMessage: String?

    /// Stops automatic paging after a failure, as every paged list in this app does.
    @Published private(set) var pagingHalted = false

    private var apiClient: APIClient?
    private var page = 1
    private let pageSize = 30
    private var hasMorePages = true
    private var busyIDs: Set<String> = []

    var isEmpty: Bool { items.isEmpty && !isLoading && errorMessage == nil }
    var canLoadMore: Bool { hasMorePages }

    func isBusy(_ item: AppNotification) -> Bool { busyIDs.contains(item.id) }

    func configure(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    /// Takes the count pushed over the socket, and pulls the list itself if it is on screen.
    ///
    /// The socket carries a count rather than the notification, so there is one shape of the
    /// DTO — the endpoint's — instead of a second built for broadcasting that would have to
    /// be kept in step with it.
    func applyUnread(_ unread: Int) {
        unreadCount = unread
        guard isVisible else { return }
        Task { await refresh() }
    }

    /// Set while the tab is on screen, so a push refetches only what somebody is looking at.
    var isVisible = false

    /// One request, count only — cheap enough to call whenever the app comes forward.
    func refreshBadge() async {
        guard let apiClient else { return }
        let response: UnreadCountResponseDTO? = try? await apiClient.send(.unreadNotificationCount)
        unreadCount = response?.unread ?? 0
    }

    func refresh() async {
        page = 1
        hasMorePages = true
        pagingHalted = false
        errorMessage = nil
        items = []
        await loadNextPage()
    }

    func loadIfNeeded() async {
        guard items.isEmpty, !isLoading else { return }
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

    /// Marks everything read, which is what opening the tab means.
    ///
    /// The badge is cleared straight away rather than after the round trip: the reader is
    /// looking at the list, so a badge still claiming unread items is simply wrong.
    func markAllRead() async {
        guard let apiClient, unreadCount > 0 else { return }
        unreadCount = 0
        try? await apiClient.sendNoContent(.markNotificationsRead)
    }

    func accept(_ item: AppNotification) async {
        await respond(item, endpoint: .acceptRequest(requestId: item.targetId ?? ""))
    }

    func decline(_ item: AppNotification) async {
        await respond(item, endpoint: .declineRequest(requestId: item.targetId ?? ""))
    }

    private func respond(_ item: AppNotification, endpoint: APIEndpoint) async {
        guard let apiClient, item.targetId != nil, !busyIDs.contains(item.id) else { return }

        busyIDs.insert(item.id)
        errorMessage = nil

        do {
            let _: RequestActionResponseDTO = try await apiClient.send(endpoint)
            // Refetched rather than patched locally: accepting writes a new notification for
            // the other person and settles this one, and the server is the only thing that
            // knows the resulting shape of the list.
            await refresh()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't answer that request."
        }

        busyIDs.remove(item.id)
    }

    private func loadNextPage() async {
        guard let apiClient, hasMorePages, !isLoading else { return }
        isLoading = true
        errorMessage = nil

        do {
            let response: NotificationListResponseDTO = try await apiClient.send(
                .notifications(page: page, pageSize: pageSize)
            )

            let known = Set(items.map(\.id))
            let fresh = response.notifications.filter { !known.contains($0.id) }
            items.append(contentsOf: fresh)
            unreadCount = response.unread

            page += 1
            hasMorePages = response.hasMore ?? !response.notifications.isEmpty
            if fresh.isEmpty && hasMorePages { pagingHalted = true }
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load your notifications."
            pagingHalted = true
        }

        isLoading = false
    }
}
