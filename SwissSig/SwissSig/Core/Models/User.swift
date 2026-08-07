import Foundation

struct User: Codable, Equatable {
    let id: String
    let email: String
    /// Present when the account came from Apple or Google, or was named at signup.
    var displayName: String?
    /// Profile picture supplied by the identity provider, if any.
    var avatarUrl: String?
    /// True when an identity provider vouched for the address.
    var emailVerified: Bool?
    /// Sign-in methods attached to this account: "PASSWORD", "APPLE", "GOOGLE".
    var providers: [String]?

    var avatarURL: URL? {
        guard let avatarUrl else { return nil }
        return URL(string: avatarUrl)
    }

    /// Something to greet the reader with, preferring what they or their provider gave us.
    var preferredName: String? {
        if let displayName, !displayName.isEmpty { return displayName }
        return email.split(separator: "@").first.map(String.init)
    }

    /// A password-less account cannot be offered "change password".
    var hasPassword: Bool {
        providers?.contains("PASSWORD") ?? true
    }
}
