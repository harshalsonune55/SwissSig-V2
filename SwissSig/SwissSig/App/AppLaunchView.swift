import SwiftUI

/// Holds the splash over the app until both the animation has had time to read and the
/// stored session has been checked.
///
/// The two conditions matter for different reasons. The minimum duration stops the mark
/// flashing for a few frames on a warm launch, which looks like a glitch rather than a
/// brand. Waiting on `isRestoringSession` stops the splash cutting away to the login
/// screen a moment before the restored session swaps it for the feed — the app would
/// appear to sign the reader out and back in.
///
/// Both are bounded: a restore that never finishes must not strand anyone on a spinner.
struct AppLaunchView: View {
    @EnvironmentObject private var appState: AppState

    @State private var isSplashFinished = false

    /// One unhurried turn of the mark. The clip itself is two seconds.
    private let minimumDuration: Duration = .milliseconds(2100)
    /// Hard ceiling on the whole splash, however slow the session check is.
    private let maximumDuration: Duration = .seconds(6)

    var body: some View {
        ZStack {
            AppRootView()

            if !isSplashFinished {
                SplashView()
                    .transition(.opacity)
                    // Above the app while it is on screen, so the feed assembling
                    // underneath is never briefly visible through it.
                    .zIndex(1)
            }
        }
        .task {
            let startedAt = ContinuousClock.now

            try? await Task.sleep(for: minimumDuration)

            // AppRootView kicks off the session restore in its own task; give it a moment
            // to land rather than cutting away mid-check.
            while appState.isRestoringSession, ContinuousClock.now - startedAt < maximumDuration {
                try? await Task.sleep(for: .milliseconds(80))
            }

            withAnimation(.easeOut(duration: 0.45)) {
                isSplashFinished = true
            }
        }
    }
}
