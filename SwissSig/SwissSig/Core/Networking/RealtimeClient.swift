import Foundation
import Combine

/// One WebSocket to the backend, shared by everything that wants to hear about changes.
///
/// Replaces the discussion room's polling loop. Polling was five seconds of latency and a
/// request every five seconds per open room; a socket is one connection that says nothing
/// until something happens.
///
/// The reconnect discipline is the same lesson as everywhere else in this app: a client
/// that answers every failure with an immediate retry is how it takes its own backend down.
/// Failures back off, and the socket is only held while the app is in front of somebody.
@MainActor
final class RealtimeClient: NSObject, ObservableObject {
    enum Event {
        case message(externalId: String, post: HackathonPost)
        case messageDeleted(externalId: String, postId: String)
        case notification(unread: Int)
    }

    /// What anything interested subscribes to.
    let events = PassthroughSubject<Event, Never>()
    @Published private(set) var isConnected = false

    private let baseURL: URL
    private let keychainStore: KeychainStore
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var reconnectAttempt = 0
    private var wantsConnection = false
    /// Rooms to re-join after a reconnect — the server forgets them when the socket dies.
    private var joinedRooms: Set<String> = []
    private var pingTask: Task<Void, Never>?

    init(baseURL: URL, keychainStore: KeychainStore) {
        self.baseURL = baseURL
        self.keychainStore = keychainStore
        super.init()
    }

    // MARK: - Lifecycle

    func connect() {
        guard !wantsConnection else { return }
        wantsConnection = true
        openSocket()
    }

    func disconnect() {
        wantsConnection = false
        pingTask?.cancel()
        pingTask = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        isConnected = false
    }

    func join(_ externalId: String) {
        joinedRooms.insert(externalId)
        send(["type": "join", "externalId": externalId])
    }

    func leave(_ externalId: String) {
        joinedRooms.remove(externalId)
        send(["type": "leave", "externalId": externalId])
    }

    // MARK: - Socket

    private func openSocket() {
        guard wantsConnection, let token = keychainStore.load()?.accessToken else { return }

        var components = URLComponents(url: baseURL.appendingPathComponent("ws"), resolvingAgainstBaseURL: false)
        // ws:// for a local http backend, wss:// for the deployed https one.
        components?.scheme = baseURL.scheme == "https" ? "wss" : "ws"
        components?.queryItems = [URLQueryItem(name: "token", value: token)]
        guard let url = components?.url else { return }

        let session = URLSession(configuration: .default)
        self.session = session
        let task = session.webSocketTask(with: url)
        self.task = task
        task.resume()

        receive()
        startPinging()
    }

    /// One receive at a time, re-armed after each message — the URLSession API delivers a
    /// single message per call rather than streaming.
    private func receive() {
        task?.receive { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch result {
                case .success(let message):
                    self.isConnected = true
                    self.reconnectAttempt = 0
                    self.handle(message)
                    self.receive()
                case .failure:
                    self.isConnected = false
                    self.scheduleReconnect()
                }
            }
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        guard case .string(let text) = message, let data = text.data(using: .utf8) else { return }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { return }

        switch envelope.type {
        case "message":
            if let externalId = envelope.externalId, let post = envelope.post {
                events.send(.message(externalId: externalId, post: post))
            }
        case "message-deleted":
            if let externalId = envelope.externalId, let postId = envelope.postId {
                events.send(.messageDeleted(externalId: externalId, postId: postId))
            }
        case "notification":
            events.send(.notification(unread: envelope.unread ?? 0))
        default:
            // An event this build does not know about is ignored rather than treated as a
            // protocol error, so a newer server does not break an older app.
            break
        }
    }

    private struct Envelope: Decodable {
        let type: String
        let externalId: String?
        let post: HackathonPost?
        let postId: String?
        let unread: Int?
    }

    private func send(_ payload: [String: String]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        task?.send(.string(text)) { _ in }
    }

    /// Keeps the connection alive through NAT timeouts, and notices a dead one sooner than
    /// the system would.
    private func startPinging() {
        pingTask?.cancel()
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                guard let self, await self.wantsConnection else { return }
                await self.sendPing()
            }
        }
    }

    private func sendPing() {
        task?.sendPing { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor [weak self] in
                self?.isConnected = false
                self?.scheduleReconnect()
            }
        }
    }

    private func scheduleReconnect() {
        guard wantsConnection else { return }

        task = nil
        pingTask?.cancel()
        pingTask = nil

        reconnectAttempt += 1
        // 1, 2, 4 … capped at 30 seconds. A phone that has been in a tunnel comes back
        // quickly; a backend that is down is not hammered while it recovers.
        let delay = min(pow(2.0, Double(reconnectAttempt - 1)), 30)

        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, self.wantsConnection else { return }
            self.openSocket()
            // The server keeps no memory of a dead socket's rooms.
            for room in self.joinedRooms {
                self.send(["type": "join", "externalId": room])
            }
        }
    }
}
