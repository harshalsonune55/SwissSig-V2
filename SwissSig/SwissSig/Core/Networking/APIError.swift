import Foundation

enum APIError: Error, LocalizedError {
    /// A stored token was rejected: the session really has ended.
    case sessionExpired
    /// The email/password or identity token just submitted was not accepted.
    case invalidCredentials(String)
    case validation(String, fields: [String: String]?)
    case rateLimited(String)
    case server(Int, String)
    case decoding
    case network(Error)
    case newsUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .sessionExpired:
            return "Your session expired. Please log in again."
        case .invalidCredentials(let message):
            return message
        case .validation(let message, _):
            return message
        case .rateLimited(let message):
            return message
        case .server(_, let message):
            return message
        case .decoding:
            return "Something went wrong reading the server response."
        case .network:
            return "Couldn't reach the server. Check your connection."
        case .newsUnavailable(let message):
            return message
        }
    }

    /// Whether retrying the same request could plausibly succeed.
    var isRetryable: Bool {
        switch self {
        case .network, .newsUnavailable, .server:
            return true
        case .sessionExpired, .invalidCredentials, .validation, .rateLimited, .decoding:
            return false
        }
    }
}

private struct BackendErrorBody: Decodable {
    let error: String
    let message: String
    let fields: [String: String]?
}

enum APIErrorMapper {
    /// - Parameter isCredentialSubmission: true when the request *was* a sign-in attempt.
    ///   A 401 then means the submitted credentials were wrong; the same status on any
    ///   other endpoint means the stored token is no longer good. Reporting both as
    ///   "session expired" told people their session had ended when they had simply
    ///   mistyped a password.
    static func map(status: Int, data: Data?, isCredentialSubmission: Bool = false) -> APIError {
        let body = data.flatMap { try? JSONDecoder().decode(BackendErrorBody.self, from: $0) }

        switch status {
        case 401:
            if isCredentialSubmission {
                return .invalidCredentials(body?.message ?? "Invalid email or password.")
            }
            return .sessionExpired
        case 400, 409:
            return .validation(body?.message ?? "Invalid request", fields: body?.fields)
        case 429:
            return .rateLimited(body?.message ?? "Too many attempts. Please wait a few minutes and try again.")
        case 502, 503:
            return .newsUnavailable(body?.message ?? "Couldn't load news right now. Please try again.")
        default:
            return .server(status, body?.message ?? "Server error (\(status))")
        }
    }
}
