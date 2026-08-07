import SwiftUI

struct FeedView: View {
    /// The feed comes in two halves: the deck of story cards, and the rail of vertical
    /// clips from regional broadcasters. They are sections of one feed rather than two
    /// tabs, which is why the switch between them sits in the feed's own bar next to the
    /// reader's avatar instead of in the app's navigation.
    enum Section: Hashable {
        case cards
        case videos
    }

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var ambient: AmbientController
    @StateObject private var viewModel = FeedViewModel()
    @StateObject private var videoViewModel = VideoFeedViewModel()
    @State private var section: Section = .cards
    @State private var buttonTrigger: CardOutcome?
    @State private var likeBurst: UUID?
    /// How far the top card has been pulled down, 0...1. Drives the refresh affordance in
    /// place of the status line.
    @State private var pullProgress: CGFloat = 0
    @State private var didReachPullThreshold = false
    /// Bumped only as the pull crosses the threshold on the way out, so the "you can let
    /// go now" tick fires once per pull rather than again on the way back.
    @State private var pullTick: UUID?
    /// The story whose comment thread is open, if any.
    @State private var commentingOn: Article?
    @Namespace private var sectionNamespace
    var onMenuTapped: (() -> Void)?

    var body: some View {
        ZStack(alignment: .top) {
            switch section {
            case .cards:
                // Belt-and-braces: nothing in the deck may paint past the screen edges.
                // Applied here rather than to the whole feed, because the video rail
                // deliberately paints under the status and tab bars.
                cardsSection
                    .clipped()
                    .zIndex(0)
            case .videos:
                // Full-bleed: the clip runs edge to edge and the bar floats over it,
                // because a Short is framed for the whole screen.
                VideoFeedView(viewModel: videoViewModel, topInset: 72)
                    .zIndex(0)

                topBarScrim
                    .zIndex(1)

                topBar
                    .zIndex(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if let likeBurst {
                LikeBurstView(trigger: likeBurst)
                    .transition(.opacity)
            }
        }
        .sensoryFeedback(.success, trigger: likeBurst)
        .sheet(item: $commentingOn) { article in
            CommentsSheet(externalId: article.id, subject: article.title)
                .environmentObject(environment)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: pullTick)
        .sensoryFeedback(.selection, trigger: section)
        .task {
            viewModel.configure(
                apiClient: environment.apiClient,
                cache: environment.savedArticlesCache,
                store: environment.userDefaultsStore,
                activityLog: environment.activityLog
            )
            await viewModel.loadInitialIfNeeded()
        }
        // Light the room from whichever card is on top, including the very first one. The
        // video rail lights itself, so the wash is only driven while the deck is showing.
        .task(id: ambientKey) {
            await ambient.update(for: section == .cards ? viewModel.articles.first : nil)
        }
    }

    /// Recomputing the wash has to happen when the section changes as well as when the top
    /// card does, otherwise switching back to the deck leaves the room lit by a clip.
    private var ambientKey: String {
        "\(section)-\(viewModel.articles.first?.id ?? "none")"
    }

    private var cardsSection: some View {
        VStack(spacing: 0) {
            topBar

            categoryBar
                .padding(.top, 14)

            if viewModel.showsErrorState {
                errorState
            } else if viewModel.showsEmptyState {
                emptyState
            } else {
                statusRow
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)

                SwipeCardStackView(
                    articles: viewModel.articles,
                    buttonTrigger: $buttonTrigger,
                    onDecided: { article, outcome in
                        switch outcome {
                        case .like:
                            likeBurst = UUID()
                            viewModel.swipe(article, direction: .like)
                        case .dislike:
                            viewModel.swipe(article, direction: .dislike)
                        case .skip:
                            viewModel.skip(article)
                        }
                    },
                    onImageUnavailable: { article in
                        viewModel.discardUnavailableImage(article)
                    },
                    onPullProgress: { progress in
                        let reached = progress >= 1
                        if reached && !didReachPullThreshold { pullTick = UUID() }
                        didReachPullThreshold = reached
                        pullProgress = progress
                    },
                    onPullRefresh: {
                        pullProgress = 0
                        didReachPullThreshold = false
                        Task { await viewModel.pullToRefresh() }
                    },
                    onDoubleTapLike: { article in
                        // Saves the story but leaves it on screen. Swiping right is the
                        // gesture that means "save *and* move on"; a double tap should not
                        // take the card away from someone still reading it.
                        likeBurst = UUID()
                        viewModel.saveInPlace(article)
                    },
                    onComment: { article in
                        commentingOn = article
                    }
                )
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .frame(maxHeight: .infinity)

                if viewModel.isLoading && viewModel.articles.isEmpty {
                    ProgressView("Loading news...")
                        .tint(AppTheme.textSecondary)
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.bottom, 24)
                }
            }

            // Inline error for when there are still cards on screen; a total failure
            // gets the full-screen `errorState` instead.
            if let errorMessage = viewModel.errorMessage, !viewModel.showsErrorState {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(AppTheme.signalBad)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .padding(.bottom, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The line above the deck does double duty: normally it says what the reader is
    /// looking at, and during a downward pull it becomes the refresh affordance. Putting
    /// it here rather than behind the deck means it is never clipped by the card that is
    /// revealing it, and it costs no extra vertical space.
    @ViewBuilder
    private var statusRow: some View {
        HStack(spacing: 8) {
            if viewModel.isRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .tint(AppTheme.textSecondary)
                Text("Updating news…")
                    .foregroundStyle(AppTheme.textSecondary)
            } else if pullProgress > 0 {
                Image(systemName: "arrow.down")
                    .rotationEffect(.degrees(pullProgress >= 1 ? 180 : 0))
                    .foregroundStyle(pullProgress >= 1 ? AppTheme.signalGood : AppTheme.textTertiary)
                Text(pullProgress >= 1 ? "Release for the latest" : "Keep pulling to refresh")
                    .foregroundStyle(pullProgress >= 1 ? AppTheme.signalGood : AppTheme.textTertiary)
            } else {
                Text(statusText)
                    .foregroundStyle(AppTheme.textTertiary)
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: pullProgress >= 1)
    }

    /// A short editorial line rather than the old "Next from 20 recent briefs | left good,
    /// right bad, up next" — that exposed an internal buffer count and described the swipe
    /// directions backwards. Gesture coaching belongs in onboarding, not on every card.
    private var statusText: String {
        viewModel.selectedCategory.topic == "top"
            ? "Personalised from your interests"
            : "\(viewModel.selectedCategory.label) · personalised for you"
    }

    /// The reader's avatar, which doubles as the way into the profile tab.
    private var avatar: Avatar {
        environment.userDefaultsStore.avatarIndex.map(Avatar.init(index:))
            ?? Avatar.forKey(appState.currentUser?.id ?? appState.currentUser?.email)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button(action: { onMenuTapped?() }) {
                AvatarImageView(
                    avatar: avatar,
                    customImage: environment.profileImageStore.image,
                    size: 42
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Your profile")

            sectionSwitcher

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                // The logo artwork ships on an opaque black tile, which reads as a
                // stray square once the backdrop is lit — clipping to the circle the
                // mark already is hides it.
                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 28, height: 28)
                    .clipShape(Circle())
                Text("SwissSig")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// Sits immediately beside the avatar, where the reader's thumb already is. Two icons
    /// rather than words: the pair has to stay narrow enough that the wordmark keeps its
    /// place on the smallest phone.
    private var sectionSwitcher: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 2) {
                sectionButton(icon: "rectangle.stack.fill", section: .cards, label: "Story cards")
                sectionButton(icon: "play.rectangle.fill", section: .videos, label: "Video news")
            }
            .padding(4)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    private func sectionButton(icon: String, section target: Section, label: String) -> some View {
        let isSelected = section == target
        return Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                section = target
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isSelected ? .black : AppTheme.textPrimary.opacity(0.75))
                .frame(width: 42, height: 32)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(Color.white)
                            .matchedGeometryEffect(id: "selectedSection", in: sectionNamespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// The bar floats over the video rail, so it needs its own shading to stay readable
    /// against whatever frame happens to be on screen.
    private var topBarScrim: some View {
        LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: 130)
            .allowsHitTesting(false)
            .ignoresSafeArea(edges: .top)
    }

    /// Unselected chips are glass rather than a flat dark fill — against the ambient
    /// wash an opaque near-black chip reads as a hole punched in the lighting.
    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(viewModel.availableCategories) { category in
                        let isSelected = category == viewModel.selectedCategory
                        Button {
                            Task { await viewModel.selectCategory(category) }
                        } label: {
                            Text(category.label)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(isSelected ? .black : AppTheme.textPrimary)
                                .padding(.horizontal, 18)
                                .frame(height: 42)
                                .background {
                                    if isSelected {
                                        Capsule().fill(Color.white)
                                    }
                                }
                                .glassEffect(isSelected ? .identity : .regular.interactive(), in: .capsule)
                                .contentShape(Capsule())
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var emptyState: some View {
        placeholderState(
            icon: "checkmark.circle",
            title: "You're all caught up",
            message: viewModel.emptyStateMessage,
            actionTitle: "Refresh"
        )
    }

    private var errorState: some View {
        placeholderState(
            icon: "wifi.exclamationmark",
            title: "Can't load the feed",
            message: viewModel.errorMessage ?? "Something went wrong.",
            actionTitle: "Try Again"
        )
    }

    private func placeholderState(icon: String, title: String, message: String, actionTitle: String) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 56))
                .foregroundStyle(AppTheme.textTertiary)
            Text(title)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(AppTheme.textPrimary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Button {
                Task { await viewModel.refresh() }
            } label: {
                Text(actionTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .padding(.horizontal, 28)
                    .frame(height: 46)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .contentShape(Capsule())
            }
            .padding(.top, 4)

            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    let environment = AppEnvironment()
    FeedView()
        .environmentObject(environment)
        .environmentObject(environment.appState)
        .environmentObject(AmbientController())
        .preferredColorScheme(.dark)
}
