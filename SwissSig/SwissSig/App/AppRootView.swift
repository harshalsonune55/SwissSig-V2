import SwiftUI

struct AppRootView: View {
    @EnvironmentObject private var appState: AppState

    private var transition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    var body: some View {
        Group {
            if !appState.hasSeenOnboarding {
                OnboardingView()
                    .transition(transition)
            } else if !appState.isAuthenticated {
                LoginView()
                    .transition(transition)
            } else {
                MainTabView()
                    .transition(transition)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.86), value: appState.hasSeenOnboarding)
        .animation(.spring(response: 0.5, dampingFraction: 0.86), value: appState.isAuthenticated)
        .preferredColorScheme(.dark)
        // Confirms a stored token is still good and refreshes the reader's profile, so
        // their identity survives relaunching the app.
        .task {
            await appState.restoreSession()
        }
    }
}

#Preview {
    let environment = AppEnvironment()
    AppRootView()
        .environmentObject(environment.appState)
        .environmentObject(environment)
        .environmentObject(environment.savedArticlesCache)
}
