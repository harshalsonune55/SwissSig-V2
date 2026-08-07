import SwiftUI

/// The video rail: full-screen vertical clips from regional broadcasters, one per screen.
///
/// The clip fills the display edge to edge and everything else — headline, publisher,
/// actions, and the feed's own bar — is layered over it. Layer order is stated explicitly
/// with `zIndex` rather than left to declaration order, because the player is a web view
/// and a UIKit view that ends up above the SwiftUI chrome swallows it entirely.
///
/// Every size is derived from the container. Nothing is allowed to size itself from its
/// content: a `WKWebView` reports its own (large) intrinsic size, and letting that reach
/// the layout system stretched the page wider than the screen, which centred the text and
/// clipped it off *both* edges.
struct VideoFeedView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @ObservedObject var viewModel: VideoFeedViewModel
    /// Space kept clear at the top for the feed's own bar, which floats over the rail.
    var topInset: CGFloat = 0

    /// Tapping pauses, and that pause belongs to the reader rather than to a clip: it is
    /// cleared as soon as they scroll on, so a paused video never blocks the rail.
    @State private var isPaused = false
    @State private var phase: YouTubePlayerPhase = .loading
    @State private var isDescriptionExpanded = false
    /// Fires the heart burst over the clip after a double tap.
    @State private var likeBurst: UUID?
    /// Bumped whenever the clip is saved, to pop the heart in the action rail.
    @State private var likePop = 0
    @State private var commentingOn: NewsVideo?

    /// Shorts are shot 9:16. Used to scale the player to cover the screen rather than be
    /// letterboxed inside it.
    private let videoAspect: CGFloat = 9.0 / 16.0

    /// Blank space added above and below the picture *inside* the web view.
    ///
    /// YouTube draws its title bar and control strip at the very top and bottom of the
    /// iframe, and `controls: 0` does not fully suppress them once a clip is paused. Making
    /// the iframe taller than the video needs pushes that chrome into letterbox bands, which
    /// the page then crops away. Deliberately vertical-only: scaling the player up in both
    /// directions also cropped the sides, and a news clip's lower third or banner — often
    /// the actual story — was the first thing to go.
    private let chromePad: CGFloat = 64

    /// Clearance for the floating tab bar, with room to spare so the headline and summary
    /// sit clearly above it rather than crowding it.
    private let bottomInset: CGFloat = 148

    /// Nudges the picture up past a plain width fit.
    ///
    /// A Short is 9:16 and the phone is roughly 9:19.5, so fitting the width leaves bands
    /// above and below. This trades a small crop for a larger picture — kept deliberately
    /// modest, because the whole point of fitting was that a news clip's banner and lower
    /// third live at the very edges of the frame and a heavy zoom eats them.
    private let pictureZoom: CGFloat = 1.09

    /// How many clips either side of the current one keep a live player. Those players are
    /// silently prebuffered, which is what makes scrolling to the next clip start straight
    /// away instead of on a spinner. One each way is the whole win; more just costs memory.
    private let preloadRadius = 1

    var body: some View {
        Group {
            if viewModel.showsErrorState {
                placeholder(
                    icon: "wifi.exclamationmark",
                    title: "Can't load video news",
                    message: viewModel.errorMessage ?? "Something went wrong."
                )
            } else if viewModel.showsEmptyState {
                // Reached by watching everything the catalogue currently has, so the offer
                // is to start again rather than to retry something that did not fail.
                placeholder(
                    icon: "checkmark.circle",
                    title: "You've seen every clip",
                    message: "New video lands through the day. Start over to watch them again.",
                    actionTitle: "Start over",
                    action: { Task { await viewModel.startOver() } }
                )
            } else if viewModel.videos.isEmpty {
                loadingState
            } else {
                rail
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .task {
            // Fetches the player runtime while the clip list is still being requested, so
            // the first video is not also paying for it.
            YouTubePlayerView.warmUp()

            viewModel.configure(
                apiClient: environment.apiClient,
                cache: environment.savedArticlesCache,
                store: environment.userDefaultsStore,
                activityLog: environment.activityLog
            )
            await viewModel.loadInitialIfNeeded()
        }
        .sheet(item: $commentingOn) { video in
            CommentsSheet(externalId: video.id, subject: video.title)
                .environmentObject(environment)
        }
        .onChange(of: viewModel.currentVideoID) { _, _ in
            isPaused = false
            likeBurst = nil
            isDescriptionExpanded = false
            phase = .loading
            // Banked the moment it reaches the screen, so it is never dealt again — even
            // if the reader closes the app without scrolling past it.
            viewModel.markCurrentAsSeen()
        }
    }

    private var rail: some View {
        GeometryReader { proxy in
            // One page per screenful, sized here rather than by anything inside it.
            let pageSize = proxy.size

            let currentIndex = viewModel.videos.firstIndex { $0.id == viewModel.currentVideoID } ?? 0

            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(viewModel.videos.enumerated()), id: \.element.id) { index, video in
                        page(
                            for: video,
                            pageSize: pageSize,
                            // Distance from the clip on screen, which decides whether this
                            // page gets a live player at all.
                            distance: abs(index - currentIndex)
                        )
                        .frame(width: pageSize.width, height: pageSize.height)
                        .onAppear { viewModel.onAppear(video) }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $viewModel.currentVideoID)
            .scrollIndicators(.hidden)
        }
        // Edge to edge: the clip runs under the status bar and the tab bar, and the chrome
        // floats on top of it.
        .ignoresSafeArea()
    }

    /// The frame the picture occupies — shared by the poster and the player so that when
    /// one replaces the other nothing moves or resizes.
    private func pictureSize(in pageSize: CGSize) -> CGSize {
        let fitted = min(pageSize.width / videoAspect, pageSize.height)
        // Never taller than the page: past that the zoom would start cropping the top and
        // bottom of the frame as well as the sides.
        let scale = min(fitted * pictureZoom, pageSize.height)
        return CGSize(width: scale * videoAspect, height: scale)
    }

    private func page(for video: NewsVideo, pageSize: CGSize, distance: Int) -> some View {
        let isCurrent = video.id == viewModel.currentVideoID
        let picture = pictureSize(in: pageSize)

        return ZStack {
            Color.black
                .zIndex(0)

            poster(for: video, pageSize: pageSize, picture: picture)
                .zIndex(1)

            // A neighbour is only built once the clip on screen is actually playing.
            // Starting both at once splits the connection two ways and made the *first*
            // clip — the one the reader is waiting on — noticeably slower to appear, which
            // is the opposite of what preloading is for.
            if distance == 0 || (distance <= preloadRadius && phase == .playing) {
                player(for: video, pageSize: pageSize, isCurrent: isCurrent)
                    .zIndex(2)
            }

            // Keeps the overlaid chrome legible over whatever frame is on screen.
            scrim
                .zIndex(3)

            if isCurrent {
                playbackIndicator
                    .zIndex(4)
            }

            if isCurrent && phase.isUnplayable {
                unplayableState(for: video)
                    .zIndex(5)
            }

            overlayChrome(for: video, pageSize: pageSize)
                .zIndex(6)

            if isCurrent, let likeBurst {
                LikeBurstView(trigger: likeBurst)
                    .allowsHitTesting(false)
                    .zIndex(7)
            }
        }
        .frame(width: pageSize.width, height: pageSize.height)
        // Nothing inside a page may paint outside it, whatever it thinks its size is.
        .clipped()
        .contentShape(Rectangle())
        // Double tap must be declared *before* the single tap, otherwise SwiftUI matches
        // the single-tap gesture first and the second tap only ever toggles pause back.
        .onTapGesture(count: 2) {
            guard isCurrent else { return }
            like(video)
        }
        .onTapGesture {
            guard isCurrent, !phase.isUnplayable else { return }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                isPaused.toggle()
            }
        }
    }

    /// Saving by double tap only ever *adds*. A second double tap unsaving the clip would
    /// mean an accidental extra tap silently undid the first one.
    private func like(_ video: NewsVideo) {
        likeBurst = UUID()
        likePop += 1

        if !viewModel.isSaved(video) {
            viewModel.toggleSaved(video)
        }
    }

    /// Sized so the whole picture is visible, with the embed's chrome padded out of sight.
    ///
    /// The clip is *fitted*, never cropped. Filling the screen would mean cutting roughly
    /// an eighth off each side, and on news video that is exactly where the banner and the
    /// lower third live — so covering the screen costs the reader the caption that carries
    /// the story. The picture takes the full width and the blurred poster fills the rest.
    ///
    /// The video letterboxes to fit inside whatever box the iframe is given, so the box is
    /// what gets chosen: the picture's own size, plus `chromePad` at each end for YouTube's
    /// bars to sit in. The outer frame then crops those two bands back off.
    private func player(for video: NewsVideo, pageSize: CGSize, isCurrent: Bool) -> some View {
        let picture = pictureSize(in: pageSize)
        let pictureWidth = picture.width
        let pictureHeight = picture.height

        return YouTubePlayerView(
            videoId: video.videoId,
            // Preloaded neighbours are built and buffered but never play.
            isActive: isCurrent && !isPaused,
            isMuted: viewModel.isMuted,
            // Only the clip on screen owns the phase; a neighbour prebuffering must not
            // drive the spinner or the error state the reader is looking at.
            onPhaseChange: { if isCurrent { phase = $0 } }
        )
        // Every gesture is SwiftUI's; see YouTubePlayerView for why.
        .allowsHitTesting(false)
        .frame(width: pictureWidth, height: pictureHeight + chromePad * 2)
        // Smaller outer frame, centred, so the padding bands holding the chrome are the
        // only thing the clip removes.
        .frame(width: pictureWidth, height: pictureHeight)
        .clipped()
        .opacity(isCurrent && phase.isUnplayable ? 0 : 1)
    }

    /// Poster shown until the player has a frame to give — loaded in two stages so
    /// something appears almost at once instead of after the video has buffered.
    ///
    /// First the 2 KB 120×90 thumbnail, which lands in a single round trip and is drawn
    /// upscaled; then the Short's full-resolution portrait poster replaces it, sharp and in
    /// exactly the player's frame, so handing over to video is seamless. This is the
    /// low-then-high-quality progression: YouTube's own player picks its bitrate adaptively
    /// and ignores requests to start low, so the part that can actually be staged is the
    /// still frame in front of it.
    private func poster(for video: NewsVideo, pageSize: CGSize, picture: CGSize) -> some View {
        ZStack {
            // Fills the letterbox bands either side of the picture. Blurring is what makes
            // a 120px-wide source acceptable at full screen, and it is cheap.
            AsyncImage(url: video.lowResPosterURL) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .interpolation(.low)
                        .aspectRatio(contentMode: .fill)
                        .blur(radius: 18, opaque: true)
                        .overlay(Color.black.opacity(0.45))
                } else {
                    Color.black
                }
            }
            .frame(width: pageSize.width, height: pageSize.height)
            .clipped()

            // The picture itself, in the player's exact frame.
            AsyncImage(
                url: video.portraitPosterURL,
                transaction: Transaction(animation: .easeIn(duration: 0.2))
            ) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                default:
                    // Still waiting on the sharp one: show the tiny frame upscaled rather
                    // than a black hole. Deliberately soft — it is standing in for detail
                    // it does not have.
                    AsyncImage(url: video.lowResPosterURL) { small in
                        if let image = small.image {
                            image
                                .resizable()
                                .interpolation(.low)
                                .aspectRatio(contentMode: .fill)
                                .blur(radius: 6, opaque: true)
                        } else {
                            Color.black
                        }
                    }
                }
            }
            .frame(width: picture.width, height: picture.height)
            .clipped()
        }
        .allowsHitTesting(false)
    }

    private var scrim: some View {
        LinearGradient(
            colors: [.black.opacity(0.65), .clear, .clear, .black.opacity(0.8)],
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var playbackIndicator: some View {
        if phase == .loading {
            ProgressView().controlSize(.large).tint(.white)
        } else if isPaused {
            Image(systemName: "play.fill")
                .font(.system(size: 56))
                .foregroundStyle(.white.opacity(0.9))
                .shadow(radius: 14)
                .transition(.scale.combined(with: .opacity))
        }
    }

    /// Everything the reader reads or presses, laid over the picture.
    private func overlayChrome(for video: NewsVideo, pageSize: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)

            HStack(alignment: .bottom, spacing: 12) {
                details(for: video)
                actions(for: video)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, bottomInset)
        // Keeps an expanded description clear of the feed's own bar at the top.
        .padding(.top, topInset)
        .frame(width: pageSize.width, height: pageSize.height, alignment: .bottom)
    }

    /// The story block. Width comes from the page rather than from the text, so a long
    /// headline wraps on screen instead of running off both edges.
    private func details(for video: NewsVideo) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(video.publisher)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)

                Text(video.regionLabel)
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.white.opacity(0.22)))

                Text(relativeTime(video.publishedAt))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
            }

            Text(video.title)
                .font(.system(size: 17, weight: .bold))
                .lineLimit(isDescriptionExpanded ? 4 : 2)
                .fixedSize(horizontal: false, vertical: true)

            if let description = video.description, !description.isEmpty {
                Text(description)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(isDescriptionExpanded ? 8 : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.7), radius: 6, y: 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                isDescriptionExpanded.toggle()
            }
        }
    }

    private func actions(for video: NewsVideo) -> some View {
        let isSaved = viewModel.isSaved(video)

        return VStack(spacing: 12) {
            actionButton(
                icon: isSaved ? "heart.fill" : "heart",
                tint: isSaved ? AppTheme.signalBad : .white,
                label: isSaved ? "Remove from saved" : "Save this clip"
            ) {
                viewModel.toggleSaved(video)
                likePop += 1
            }
            // Springs out and settles back each time the clip is saved — from the button
            // or from a double tap on the video, since both bump the same counter.
            .scaleEffect(isSaved ? 1.12 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.45), value: likePop)
            .sensoryFeedback(.impact(weight: .medium), trigger: likePop)

            actionButton(
                icon: "bubble.right",
                tint: .white,
                label: "Comments"
            ) {
                commentingOn = video
            }

            actionButton(
                icon: viewModel.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                tint: .white,
                label: viewModel.isMuted ? "Unmute" : "Mute"
            ) {
                viewModel.isMuted.toggle()
            }

            if let watchURL = video.watchURL {
                ShareLink(item: watchURL, subject: Text(video.title)) {
                    actionIcon(systemName: "square.and.arrow.up", tint: .white)
                }
                .accessibilityLabel("Share this clip")
            }
        }
        .fixedSize()
    }

    private func actionButton(icon: String, tint: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            actionIcon(systemName: icon, tint: tint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func actionIcon(systemName: String, tint: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(Circle())
    }

    /// Shown only when YouTube itself reports a failure, with the cause it gave.
    private func unplayableState(for video: NewsVideo) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "play.slash.fill")
                .font(.system(size: 34))
                .foregroundStyle(.white.opacity(0.8))
            Text(phase.failureReason ?? "This clip can only be played on YouTube")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if let watchURL = video.watchURL {
                Link(destination: watchURL) {
                    Text("Watch on YouTube")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, 22)
                        .frame(height: 42)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .contentShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private var loadingState: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
                .tint(.white)
            Text("Gathering clips from newsrooms near you")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private func placeholder(
        icon: String,
        title: String,
        message: String,
        actionTitle: String = "Try Again",
        action: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 52))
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
                if let action { action() } else { Task { await viewModel.refresh() } }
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
        }
    }

    private func relativeTime(_ iso8601: String) -> String {
        guard let date = ISO8601DateFormatter().date(from: iso8601) else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

#Preview {
    let environment = AppEnvironment()
    let viewModel = VideoFeedViewModel()

    VideoFeedView(viewModel: viewModel, topInset: 72)
        .environmentObject(environment)
        .preferredColorScheme(.dark)
        .task {
            // A real Short, so the preview shows the actual fit and layer order rather
            // than a placeholder rectangle.
            viewModel.seed([
                NewsVideo(
                    id: "preview",
                    videoId: "V8FagbVEzDc",
                    title: "Spain Wildfire News: Drone Footage Shows Massive Blaze, Burnt Forests Near Madrid",
                    description: "Drone footage captures the aftermath of Spain's record wildfire crisis, showing scorched earth and smoke-covered landscapes near Madrid.",
                    url: "https://www.youtube.com/shorts/V8FagbVEzDc",
                    thumbnailUrl: "https://i3.ytimg.com/vi/V8FagbVEzDc/hqdefault.jpg",
                    publisher: "NDTV",
                    channelUrl: nil,
                    country: "in",
                    region: "asia",
                    publishedAt: "2026-07-28T13:00:10.000Z"
                )
            ])
        }
}
