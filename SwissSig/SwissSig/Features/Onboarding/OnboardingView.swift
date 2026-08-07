import SwiftUI
import UIKit

struct OnboardingView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel = OnboardingViewModel()
    @StateObject private var newsroomDirectory = NewsroomDirectory()

    var body: some View {
        VStack {
            HStack {
                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 28, height: 28)

                Text("SwissSig")
                    .font(.subheadline)
                    .fontWeight(.bold)
                    .foregroundStyle(AppTheme.textPrimary)

                Spacer()

                // Stays available on the location page so declining is a one-tap
                // choice, not something the reader has to go through the system
                // prompt to express.
                Button(viewModel.isAwaitingLocationAnswer ? "Not now" : "Skip") {
                    if viewModel.isAwaitingLocationAnswer {
                        viewModel.markLocationSkipped()
                    }
                    complete()
                }
                .foregroundStyle(AppTheme.textSecondary)
                .opacity(showsSkipButton ? 1 : 0)
                .disabled(!showsSkipButton)
            }
            .padding()

            TabView(selection: $viewModel.currentPage) {
                ForEach(Array(viewModel.pages.enumerated()), id: \.element.id) { index, page in
                    OnboardingPageView(
                        page: page,
                        isActive: index == viewModel.currentPage,
                        newsrooms: newsroomDirectory.newsrooms,
                        footnote: index == viewModel.currentPage ? viewModel.locationStatusText : nil
                    ) {
                        if page.kind == .profileSetup {
                            OnboardingProfileSetupView(
                                name: $viewModel.name,
                                language: $viewModel.language
                            )
                        }
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.spring(response: 0.5, dampingFraction: 0.86), value: viewModel.currentPage)
            .onChange(of: viewModel.currentPage) { _, _ in
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }

            OnboardingPageIndicator(pageCount: viewModel.pages.count, currentPage: viewModel.currentPage)
                .padding(.bottom, 24)

            Button {
                primaryAction()
            } label: {
                Text(viewModel.primaryButtonTitle)
                    .font(.headline)
                    .foregroundStyle(viewModel.isPrimaryButtonEnabled ? .black : Color(hex: 0x707070))
                    .frame(maxWidth: .infinity, minHeight: 26)
                    .padding()
                    .background(viewModel.isPrimaryButtonEnabled ? AppTheme.textPrimary : Color(hex: 0x232323))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .contentShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(!viewModel.isPrimaryButtonEnabled)
            .animation(.easeInOut(duration: 0.2), value: viewModel.primaryButtonTitle)
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.background)
        .task {
            // Unauthenticated on purpose — this runs before anyone has an account. The
            // built-in marks are already on screen, so a slow or failed fetch changes
            // nothing the reader is waiting for.
            await newsroomDirectory.loadIfNeeded(baseURL: AppConfiguration.apiBaseURL)
        }
    }

    private var showsSkipButton: Bool {
        !viewModel.isLastPage || viewModel.isAwaitingLocationAnswer
    }

    private func primaryAction() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        if viewModel.isAwaitingLocationAnswer {
            // The system prompt is modal; once it's answered the button turns into
            // "Get Started" and the reader continues.
            Task { await viewModel.requestLocation(using: environment.locationService) }
            return
        }

        if viewModel.isLastPage {
            complete()
        } else {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) {
                viewModel.advance()
            }
        }
    }

    private func complete() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        viewModel.persistPreferences(to: environment.userDefaultsStore)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) {
            appState.completeOnboarding()
        }
    }
}

private struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

#Preview {
    OnboardingView()
        .environmentObject(AppEnvironment().appState)
        .preferredColorScheme(.dark)
}
