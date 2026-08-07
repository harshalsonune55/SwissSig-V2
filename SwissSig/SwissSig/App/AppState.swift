import Foundation
import Combine

@MainActor
final class AppState: ObservableObject {
    @Published var hasSeenOnboarding: Bool
    @Published var currentUser: User?
    @Published var isAuthenticated: Bool
    /// True while a stored token is being checked on launch.
    @Published private(set) var isRestoringSession = false

    private let keychainStore: KeychainStore
    private let userDefaultsStore: UserDefaultsStore
    private let savedArticlesCache: SavedArticlesCache
    private let activityLog: ActivityLog
    private let profileImageStore: ProfileImageStore

    /// Assigned by AppEnvironment once the client exists, since the client needs the
    /// keychain this object also holds.
    var apiClient: APIClient?

    init(
        keychainStore: KeychainStore,
        userDefaultsStore: UserDefaultsStore,
        savedArticlesCache: SavedArticlesCache,
        activityLog: ActivityLog,
        profileImageStore: ProfileImageStore
    ) {
        self.keychainStore = keychainStore
        self.userDefaultsStore = userDefaultsStore
        self.savedArticlesCache = savedArticlesCache
        self.activityLog = activityLog
        self.profileImageStore = profileImageStore
        self.hasSeenOnboarding = userDefaultsStore.hasSeenOnboarding
        self.isAuthenticated = keychainStore.load().map { !$0.isExpired } ?? false
        self.currentUser = userDefaultsStore.cachedUser
    }

    func completeOnboarding() {
        userDefaultsStore.hasSeenOnboarding = true
        hasSeenOnboarding = true
    }

    func login(user: User, token: AuthToken) {
        keychainStore.save(token)
        userDefaultsStore.cachedUser = user
        currentUser = user
        isAuthenticated = true
    }

    /// Confirms the stored token still works and refreshes the profile behind it.
    ///
    /// Without this the app had no way to recover the reader's identity after a relaunch —
    /// their email and name simply went missing, and the only sign that a token had gone
    /// stale was the next unrelated request failing.
    func restoreSession() async {
        guard isAuthenticated, let apiClient else { return }

        isRestoringSession = true
        defer { isRestoringSession = false }

        do {
            let response: CurrentUserResponseDTO = try await apiClient.send(.currentUser)
            userDefaultsStore.cachedUser = response.user
            currentUser = response.user
        } catch APIError.sessionExpired {
            logout()
        } catch {
            // Offline, or the server is down: keep the cached identity rather than signing
            // someone out because their train went into a tunnel.
        }
    }

    /// Clears the session *and* everything about the previous reader held on this device, so
    /// the next person to sign in on a shared phone does not inherit their saved stories,
    /// reading history, name or avatar.
    func logout() {
        keychainStore.clear()
        savedArticlesCache.clearAll()
        activityLog.reset()
        // Their photo is as personal as anything else on the device.
        profileImageStore.clear()
        userDefaultsStore.clearAccountData()

        currentUser = nil
        isAuthenticated = false
    }

    /// Deletes the account server-side, then wipes the device exactly as logout does.
    func deleteAccount() async throws {
        guard let apiClient else { throw APIError.network(URLError(.notConnectedToInternet)) }
        try await apiClient.sendNoContent(.deleteAccount)
        logout()
    }
}
