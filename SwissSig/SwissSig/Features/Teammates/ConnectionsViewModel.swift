import Foundation
import Combine

/// Requests in, requests out, and people you're connected to.
///
/// One model rather than three, because accepting has to move a row out of the inbox and
/// into the connections list in the same UI transaction. Split across three models that
/// would be two independent refreshes and a visible flicker of inconsistency.
@MainActor
final class ConnectionsViewModel: ObservableObject {
    @Published private(set) var incoming: [ConnectionRequestItem] = []
    @Published private(set) var outgoing: [ConnectionRequestItem] = []
    @Published private(set) var connections: [TeammateConnection] = []

    @Published private(set) var isLoading = false
    @Published private(set) var busyRequestIDs: Set<String> = []
    @Published var errorMessage: String?

    /// Set when any of the three lists fails, so nothing auto-retries into a rate limit.
    @Published private(set) var pagingHalted = false

    private var apiClient: APIClient?
    private var loaded = false

    var pendingCount: Int { incoming.count }

    func configure(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func loadIfNeeded() async {
        guard !loaded else { return }
        loaded = true
        await refresh()
    }

    /// All three lists together. Only the first page of each: these are short lists by
    /// nature, and a "load more" on an inbox is a screen nobody reaches.
    func refresh() async {
        guard let apiClient, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        pagingHalted = false

        do {
            async let inbox: ConnectionRequestListResponseDTO = apiClient.send(
                .incomingRequests(page: 1, pageSize: 50)
            )
            async let sent: ConnectionRequestListResponseDTO = apiClient.send(
                .outgoingRequests(page: 1, pageSize: 50)
            )
            async let made: ConnectionListResponseDTO = apiClient.send(
                .connections(page: 1, pageSize: 50)
            )

            incoming = try await inbox.requests
            outgoing = try await sent.requests
            connections = try await made.connections
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't load your connections."
            pagingHalted = true
        }

        isLoading = false
    }

    func accept(_ request: ConnectionRequestItem) async {
        await respond(to: request, endpoint: .acceptRequest(requestId: request.id)) { [weak self] in
            // Removed from the inbox immediately; the connections list is then refetched
            // because only the server can supply the contact details that just unlocked.
            self?.incoming.removeAll { $0.id == request.id }
        }
        await refreshConnectionsOnly()
    }

    func decline(_ request: ConnectionRequestItem) async {
        await respond(to: request, endpoint: .declineRequest(requestId: request.id)) { [weak self] in
            self?.incoming.removeAll { $0.id == request.id }
        }
    }

    func withdraw(_ request: ConnectionRequestItem) async {
        guard let apiClient, !busyRequestIDs.contains(request.id) else { return }

        busyRequestIDs.insert(request.id)
        let index = outgoing.firstIndex(of: request)
        outgoing.removeAll { $0.id == request.id }

        do {
            try await apiClient.sendNoContent(.withdrawRequest(requestId: request.id))
        } catch {
            // Put back where it was: a row that vanishes and then silently returns on the
            // next refresh is worse than one that never left.
            if let index { outgoing.insert(request, at: min(index, outgoing.count)) }
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't withdraw that request."
        }

        busyRequestIDs.remove(request.id)
    }

    func disconnect(_ connection: TeammateConnection) async {
        guard let apiClient else { return }

        let index = connections.firstIndex(of: connection)
        connections.removeAll { $0.id == connection.id }

        do {
            try await apiClient.sendNoContent(.removeConnection(connectionId: connection.id))
        } catch {
            if let index { connections.insert(connection, at: min(index, connections.count)) }
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't remove that connection."
        }
    }

    private func respond(
        to request: ConnectionRequestItem,
        endpoint: APIEndpoint,
        onSuccess: @escaping () -> Void
    ) async {
        guard let apiClient, !busyRequestIDs.contains(request.id) else { return }

        busyRequestIDs.insert(request.id)
        errorMessage = nil

        do {
            let _: RequestActionResponseDTO = try await apiClient.send(endpoint)
            onSuccess()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? "Couldn't answer that request."
        }

        busyRequestIDs.remove(request.id)
    }

    private func refreshConnectionsOnly() async {
        guard let apiClient else { return }
        do {
            let response: ConnectionListResponseDTO = try await apiClient.send(.connections(page: 1, pageSize: 50))
            connections = response.connections
        } catch {
            // The accept itself succeeded; the list catches up on the next refresh.
        }
    }
}
