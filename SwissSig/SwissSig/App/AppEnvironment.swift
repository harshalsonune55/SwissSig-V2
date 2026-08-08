import Foundation
import Combine

/// Composition root: builds the shared services once and wires them together.
@MainActor
final class AppEnvironment: ObservableObject {
    let apiClient: APIClient
    let keychainStore: KeychainStore
    let userDefaultsStore: UserDefaultsStore
    let savedArticlesCache: SavedArticlesCache
    let appState: AppState
    let locationService: LocationService
    let activityLog: ActivityLog
    let profileImageStore: ProfileImageStore
    let realtime: RealtimeClient

    init() {
        // Per-configuration, so Debug can point at a development server while Release
        // points at production HTTPS. Change the Debug address in the target's
        // API_BASE_URL build setting — `ipconfig getifaddr en0` gives the Mac's current
        // LAN IP if a physical device can't reach the backend.
        let baseURL = AppConfiguration.apiBaseURL

        let keychainStore = KeychainStore()
        let userDefaultsStore = UserDefaultsStore()
        let savedArticlesCache = SavedArticlesCache()
        let activityLog = ActivityLog()
        let profileImageStore = ProfileImageStore()
        let apiClient = APIClient(baseURL: baseURL, keychainStore: keychainStore)
        let realtime = RealtimeClient(baseURL: baseURL, keychainStore: keychainStore)
        // AppState owns clearing local data on logout, so it needs the stores that hold it.
        let appState = AppState(
            keychainStore: keychainStore,
            userDefaultsStore: userDefaultsStore,
            savedArticlesCache: savedArticlesCache,
            activityLog: activityLog,
            profileImageStore: profileImageStore
        )

        self.realtime = realtime
        self.keychainStore = keychainStore
        self.userDefaultsStore = userDefaultsStore
        self.savedArticlesCache = savedArticlesCache
        self.activityLog = activityLog
        self.profileImageStore = profileImageStore
        self.apiClient = apiClient
        self.appState = appState
        self.locationService = LocationService(store: userDefaultsStore)

        appState.apiClient = apiClient
        apiClient.onUnauthorized = { [weak appState, weak realtime] in
            // The socket authenticated with the same token, so it is no better than the
            // session it outlived.
            realtime?.disconnect()
            appState?.logout()
        }
    }
}
