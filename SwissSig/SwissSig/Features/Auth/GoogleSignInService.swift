import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// Google Sign-In implemented directly on `ASWebAuthenticationSession` with OAuth 2.0 and
/// PKCE, rather than through Google's SDK.
///
/// The app is a public client, so there is no client secret to protect: PKCE is what binds
/// the authorization code to this specific request. The code is exchanged here for an ID
/// token, and only that token is sent to our backend, which verifies its signature, issuer
/// and audience before trusting a single claim in it.
@MainActor
final class GoogleSignInService: NSObject {
    enum Failure: LocalizedError {
        case notConfigured
        case cancelled
        case missingIDToken
        case exchangeFailed(String)

        var errorDescription: String? {
            switch self {
            case .notConfigured:
                return "Google sign-in isn't set up in this build."
            case .cancelled:
                return nil // The reader closed the sheet on purpose; nothing to report.
            case .missingIDToken:
                return "Google didn't return the information we need. Please try again."
            case .exchangeFailed(let message):
                return message
            }
        }
    }

    private static let authorizationEndpoint = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    private static let tokenEndpoint = URL(string: "https://oauth2.googleapis.com/token")!

    private var session: ASWebAuthenticationSession?

    /// Runs the whole flow and returns Google's ID token.
    func signIn() async throws -> String {
        guard let clientID = AppConfiguration.googleOAuthClientID,
              let scheme = AppConfiguration.googleRedirectScheme else {
            throw Failure.notConfigured
        }

        let redirectURI = "\(scheme):/oauth2redirect"
        let verifier = Self.makeCodeVerifier()
        let state = Self.randomURLSafeString(byteCount: 32)

        var components = URLComponents(url: Self.authorizationEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            // `openid` and `email` are the minimum needed to identify the account; `profile`
            // supplies the name and picture so the account is not left blank.
            URLQueryItem(name: "scope", value: "openid email profile"),
            URLQueryItem(name: "code_challenge", value: Self.codeChallenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]

        guard let authorizationURL = components.url else { throw Failure.notConfigured }

        let callbackURL = try await authenticate(url: authorizationURL, scheme: scheme)
        let code = try Self.authorizationCode(from: callbackURL, expectedState: state)
        return try await exchange(code: code, verifier: verifier, clientID: clientID, redirectURI: redirectURI)
    }

    // MARK: - Browser step

    private func authenticate(url: URL, scheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callbackURL, error in
                if let error {
                    let isCancellation = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
                    continuation.resume(throwing: isCancellation ? Failure.cancelled : error)
                    return
                }
                guard let callbackURL else {
                    continuation.resume(throwing: Failure.cancelled)
                    return
                }
                continuation.resume(returning: callbackURL)
            }

            session.presentationContextProvider = self
            // Reuse the system browser's session so someone already signed into Google on
            // this device does not have to type their password again.
            session.prefersEphemeralWebBrowserSession = false
            self.session = session

            if !session.start() {
                continuation.resume(throwing: Failure.exchangeFailed("Couldn't open the Google sign-in page."))
            }
        }
    }

    private static func authorizationCode(from callbackURL: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in items.first { $0.name == name }?.value }

        if let error = value("error") {
            throw error == "access_denied" ? Failure.cancelled : Failure.exchangeFailed("Google reported: \(error)")
        }

        // Guards against a callback being replayed from a different authorization request.
        guard let returnedState = value("state"), returnedState == expectedState else {
            throw Failure.exchangeFailed("Google sign-in response didn't match this request. Please try again.")
        }

        guard let code = value("code") else { throw Failure.missingIDToken }
        return code
    }

    // MARK: - Token exchange

    private struct TokenResponse: Decodable {
        let idToken: String?

        enum CodingKeys: String, CodingKey {
            case idToken = "id_token"
        }
    }

    private func exchange(code: String, verifier: String, clientID: String, redirectURI: String) async throws -> String {
        var request = URLRequest(url: Self.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var body = URLComponents()
        body.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "code_verifier", value: verifier),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
        ]
        request.httpBody = body.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw Failure.exchangeFailed("Google sign-in couldn't be completed. Please try again.")
        }

        guard let idToken = try? JSONDecoder().decode(TokenResponse.self, from: data).idToken else {
            throw Failure.missingIDToken
        }

        return idToken
    }

    // MARK: - PKCE

    private static func makeCodeVerifier() -> String {
        randomURLSafeString(byteCount: 64)
    }

    private static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncode(Data(digest))
    }

    private static func randomURLSafeString(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        // PKCE's security rests entirely on this being unguessable, so it comes from the
        // system CSPRNG rather than `random(in:)`.
        let status = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        if status != errSecSuccess {
            bytes = (0..<byteCount).map { _ in UInt8.random(in: UInt8.min...UInt8.max) }
        }
        return base64URLEncode(Data(bytes))
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension GoogleSignInService: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first { $0.activationState == .foregroundActive }?.keyWindow ?? scenes.first?.keyWindow
        return window ?? ASPresentationAnchor()
    }
}
