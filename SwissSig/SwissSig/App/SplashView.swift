import SwiftUI

/// The screen the app opens on: the SwissSig mark turning, over the app's own black.
///
/// Deliberately the same `LoadingAnimationView` used everywhere else rather than a
/// separate startup asset, so the mark the reader meets first is the one they go on
/// seeing whenever the app is busy.
struct SplashView: View {
    var body: some View {
        ZStack {
            AppTheme.background
                .ignoresSafeArea()

            VStack(spacing: 22) {
                LoadingAnimationView(size: 96)

                Text("SwissSig")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
            }
        }
    }
}

#Preview {
    SplashView()
        .preferredColorScheme(.dark)
}
