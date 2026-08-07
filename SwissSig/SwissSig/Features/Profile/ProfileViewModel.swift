import Foundation
import Combine

@MainActor
final class ProfileViewModel: ObservableObject {
    func logout(appState: AppState, cache: SavedArticlesCache, activityLog: ActivityLog) {
        appState.logout()
        cache.clearAll()
        activityLog.reset()
    }
}
