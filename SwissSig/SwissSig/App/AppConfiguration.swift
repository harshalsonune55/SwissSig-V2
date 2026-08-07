import Foundation

/// Values that differ between Debug, Staging and Release, read from the bundle rather than
/// hard-coded in Swift.
///
/// The base URL used to be a literal LAN address in `AppEnvironment`, which meant the app
/// stopped working the moment the Mac changed Wi-Fi network — and would never have worked
/// on cellular, TestFlight or the App Store. It now comes from the `API_BASE_URL` build
/// setting, surfaced through Info.plist as `APIBaseURL`.
enum AppConfiguration {
    /// Used only if the build setting is missing entirely, which means a misconfigured
    /// project rather than a normal run. The Simulator can reach the Mac on localhost.
    private static let fallbackBaseURL = URL(string: "http://localhost:4000")!

    static let apiBaseURL: URL = {
        guard let raw = string(for: "APIBaseURL"), let url = URL(string: raw), url.scheme != nil else {
            assertionFailure("APIBaseURL is not set — check the API_BASE_URL build setting.")
            return fallbackBaseURL
        }
        return url
    }()

    /// Nil when Google Sign-In has not been configured for this build, in which case the
    /// button is hidden instead of offering a flow that cannot complete.
    static let googleOAuthClientID: String? = string(for: "GoogleOAuthClientID")

    /// Google requires the OAuth redirect to use the reversed client ID as its scheme.
    static var googleRedirectScheme: String? {
        guard let clientID = googleOAuthClientID else { return nil }
        let suffix = ".apps.googleusercontent.com"
        guard clientID.hasSuffix(suffix) else { return nil }
        return "com.googleusercontent.apps." + String(clientID.dropLast(suffix.count))
    }

    static var isGoogleSignInAvailable: Bool { googleRedirectScheme != nil }

    /// Sign in with Apple needs the `com.apple.developer.applesignin` entitlement, which a
    /// free Personal Team is not permitted to request — Xcode refuses to build for a device
    /// at all in that case. The `APPLE_SIGNIN_ENABLED` build setting therefore controls both
    /// the entitlement and this flag together, so the button is never shown for a build that
    /// physically cannot complete the flow.
    static var isAppleSignInAvailable: Bool {
        guard let raw = string(for: "AppleSignInEnabled") else { return false }
        return ["yes", "true", "1"].contains(raw.lowercased())
    }

    /// Info.plist values that interpolate a build setting come back as the empty string
    /// when that setting is unset, so blank is treated the same as absent.
    private static func string(for key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
