import Foundation

struct CredentialsRequest: Encodable {
    let email: String
    let password: String
    var displayName: String?
}

/// Body for `/api/auth/apple` and `/api/auth/google`. The app performs the sign-in and
/// forwards the resulting identity token; the backend verifies its signature, issuer and
/// audience, so nothing sent here is taken on trust.
struct SocialSignInRequest: Encodable {
    let identityToken: String
    /// Apple returns the user's name only on the very first authorization, so it is passed
    /// along at that moment or the account stays nameless forever.
    var fullName: String?
}

struct AuthResponseDTO: Decodable {
    let user: User
    let accessToken: String
    let expiresIn: TimeInterval
}

/// Response from `/api/auth/me`, used to restore the signed-in identity on launch.
struct CurrentUserResponseDTO: Decodable {
    let user: User
}
