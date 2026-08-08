import Foundation
import Combine

/// One thing that happened involving the reader.
struct AppNotification: Identifiable, Hashable {
    enum Kind {
        case connectionRequest
        case connectionAccepted
    }

    let id: String
    let kind: Kind
    let person: TeammateProfile
    let hackathonTitle: String?
    let happenedAt: Date?
    /// The request behind a pending invitation, so it can be answered from here.
    let requestID: String?

    var message: String {
        switch kind {
        case .connectionRequest: return "wants to team up"
        case .connectionAccepted: return "accepted your request"
        }
    }
}

/// The notifications tab, and the badge on the tab bar.
///
/// Derived from connection activity rather than a notifications table. There is no such
/// table, and inventing one to hold rows that can already be computed from requests and
/// connections would mean two sources of truth for the same events — and a migration
/// before the feature has proved what it needs to hold. When there are events that *cannot*
/// be derived, that is the moment to add one.
@MainActor
final class NotificationsViewModel: ObservableObject {
    @Published private(set) var items: [AppNotification] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    /// What the tab bar badges. Pending requests only — an accepted connection is news,
    /// not something waiting on the reader.
    @Published private(set) var pendingCount = 0

    private var apiClient: APIClient?
    /// Ids already seen, so a notification stops being "new" once the tab has been opened.
    private var seen: Set<String> = []

    func configure(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func isUnread(_ item: AppNotification) -> Bool { !seen.contains(item.id) }

    func markAllRead() {
        seen.formUnion(items.map(\.id))
    }

    /// Cheap enough to call whenever the app comes forward. One request, count only.
    func refreshBadge() async {
        guard let apiClient else { return }
        let response: PendingCountResponseDTO? = try? await apiClient.send(.pendingRequestCount)
        pendingCount = response?.pending ?? 0
    }

    func load() async {
        guard let apiClient, !isLoading else { return }
        isLoading = true
        errorMessage = nil

        do {
            async let inbox: ConnectionRequestListResponseDTO = apiClient.send(
                .incomingRequests(page: 1, pageSize: 50)
            )
            async let made: ConnectionListResponseDTO = apiClient.send(
                .connections(page: 1, pageSize: 50)
            )

            let requests = try await inbox.requests
            let connections = try await made.connections

            let asks = requests.map {
                AppNotification(
                    id: "request-\($0.id)",
                    kind: .connectionRequest,
                    person: $0.person,
                    hackathonTitle: $0.hackathonTitle,
                    happenedAt: $0.sentAt,
                    requestID: $0.id
                )
            }

            let accepts = connections.map {
                AppNotification(
                    id: "connection-\($0.id)",
                    kind: .connectionAccepted,
                    person: $0.person,
                    hackathonTitle: $0.hackathonTitle,
                    happenedAt: $0.madeAt,
                    requestID: nil
                )
            }

            // Newest first, with anything undated last rather than sorted to the top by a
            // distantPast that would put missing timestamps above real ones.
            items = (asks + accepts).sorted {
                ($0.happenedAt ?? .distantPast) > ($1.happenedAt ?? .distantPast)
            }
            pendingCount = requests.count
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load your notifications."
        }

        isLoading = false
    }

    func accept(_ item: AppNotification) async {
        guard let apiClient, let requestID = item.requestID else { return }
        let _: RequestActionResponseDTO? = try? await apiClient.send(.acceptRequest(requestId: requestID))
        await load()
    }

    func decline(_ item: AppNotification) async {
        guard let apiClient, let requestID = item.requestID else { return }
        let _: RequestActionResponseDTO? = try? await apiClient.send(.declineRequest(requestId: requestID))
        await load()
    }
}
