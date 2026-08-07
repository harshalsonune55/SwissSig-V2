import Foundation

final class APIClient {
    private let baseURL: URL
    private let keychainStore: KeychainStore
    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    /// Set by AppState so a 401 from any request can force a logout.
    var onUnauthorized: (() -> Void)?

    init(baseURL: URL, keychainStore: KeychainStore, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.keychainStore = keychainStore
        self.session = session
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()
    }

    func send<Res: Decodable>(_ endpoint: APIEndpoint) async throws -> Res {
        try await performRequest(endpoint, bodyData: nil)
    }

    func send<Req: Encodable, Res: Decodable>(_ endpoint: APIEndpoint, body: Req) async throws -> Res {
        let bodyData: Data
        do {
            bodyData = try encoder.encode(body)
        } catch {
            throw APIError.decoding
        }
        return try await performRequest(endpoint, bodyData: bodyData)
    }

    func sendNoContent(_ endpoint: APIEndpoint) async throws {
        let request = try buildRequest(endpoint, bodyData: nil)
        do {
            let (data, response) = try await session.data(for: request)
            try validate(response: response, data: data, endpoint: endpoint)
        } catch let error as APIError {
            handleUnauthorizedIfNeeded(error)
            throw error
        } catch {
            throw APIError.network(error)
        }
    }

    private func performRequest<Res: Decodable>(_ endpoint: APIEndpoint, bodyData: Data?) async throws -> Res {
        let request = try buildRequest(endpoint, bodyData: bodyData)
        do {
            let (data, response) = try await session.data(for: request)
            try validate(response: response, data: data, endpoint: endpoint)
            do {
                return try decoder.decode(Res.self, from: data)
            } catch {
                throw APIError.decoding
            }
        } catch let error as APIError {
            handleUnauthorizedIfNeeded(error)
            throw error
        } catch {
            throw APIError.network(error)
        }
    }

    private func buildRequest(_ endpoint: APIEndpoint, bodyData: Data?) throws -> URLRequest {
        var components = URLComponents(url: baseURL.appendingPathComponent(endpoint.path), resolvingAgainstBaseURL: false)
        components?.queryItems = endpoint.queryItems

        guard let url = components?.url else {
            throw APIError.network(URLError(.badURL))
        }

        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        if let bodyData {
            request.httpBody = bodyData
        }

        if endpoint.requiresAuth, let token = keychainStore.load() {
            request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        }

        return request
    }

    private func validate(response: URLResponse, data: Data?, endpoint: APIEndpoint) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.network(URLError(.badServerResponse))
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw APIErrorMapper.map(
                status: httpResponse.statusCode,
                data: data,
                isCredentialSubmission: endpoint.handlesUnauthorizedItself
            )
        }
    }

    /// Only a rejected *stored* token forces a sign-out. A failed sign-in attempt maps to
    /// `.invalidCredentials`, which deliberately does not land here — otherwise mistyping a
    /// password on the login screen would tear down the session the user is trying to start.
    private func handleUnauthorizedIfNeeded(_ error: APIError) {
        if case .sessionExpired = error {
            onUnauthorized?()
        }
    }
}
