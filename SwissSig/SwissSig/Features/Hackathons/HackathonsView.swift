import SwiftUI

/// Hackathons, laid out the way the App Store lays out apps: a horizontally paging row of
/// feature cards for the listings worth stopping on, then the rest grouped by how soon
/// they close.
///
/// This replaced a vertical swipe deck. The deck showed one card at a time and gave no
/// sense of what else was there, which is the wrong shape for a catalogue people scan for
/// a deadline — you cannot compare two hackathons you can't see at once.
struct HackathonsView: View {
    /// Opens the profile, the same way the feed's avatar does.
    var onProfileTapped: (() -> Void)?

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var appState: AppState

    /// One observed path, whether the model is made here or handed in.
    ///
    /// This was previously two properties — a `@StateObject` for normal use and a plain
    /// `let` for injection — and the injected one published nothing, so a liked card never
    /// redrew. Seeding the `StateObject` instead keeps previews and diagnostics on exactly
    /// the same observation the app uses.
    @StateObject private var viewModel: HackathonsViewModel

    /// Explicit rather than memberwise, because the seeded `StateObject` above needs one —
    /// which means every stored property has to be listed here too.
    init(viewModel: HackathonsViewModel? = nil, onProfileTapped: (() -> Void)? = nil) {
        _viewModel = StateObject(wrappedValue: viewModel ?? HackathonsViewModel())
        self.onProfileTapped = onProfileTapped
    }

    @Environment(\.openURL) private var openURL
    /// Lights the room behind the page from the feature card currently on screen. Held here
    /// rather than pushed into the shared `AmbientController` so the wash cannot outlive
    /// this tab — the liked and profile tabs have nothing to reset it with.
    @State private var palette: AmbientPalette = .neutral
    /// Which feature card the carousel has settled on, which is what the wash follows.
    @State private var featuredID: String?
    /// The hackathon whose teammate roster is open, if any.
    @State private var findingTeammatesFor: Hackathon?
    /// The hackathon whose discussion room is open, if any.
    @State private var discussingHackathon: Hackathon?
    @Environment(\.scenePhase) private var scenePhase
    /// The card the timer last moved to, so a reader's own swipe can be told apart from it.
    @State private var autoAdvancedTo: String?
    /// When cycling may resume after the reader took over.
    @State private var pausedUntil: Date?
    /// Hidden once the page has been scrolled past a threshold, so the reader gets the
    /// screen back. A small threshold rather than any movement at all, or the bar flickers
    /// on the elastic bounce at the top.
    @State private var headerHidden = false

    /// The carousel's own width, measured rather than inferred.
    @State private var carouselWidth: CGFloat = 0

    /// Inset either side of a feature card, and the gap between two of them.
    private let cardInset: CGFloat = 20
    /// Equal to `cardInset` on purpose. The next column begins at
    /// `cardInset + cardWidth + cardGap`, so any gap *smaller* than the inset leaves a sliver
    /// of it showing past the screen edge — at 12 that was an 8pt strip of the next
    /// hackathon's thumbnail, too narrow to read as "there is more" and too wide to look
    /// deliberate. Matching the inset lands the next column exactly on the edge.
    private let cardGap: CGFloat = 20

    /// One page of the carousel: the full measured width of the scroll view.
    ///
    /// The card's own inset lives inside this, not outside it. Sizing the *item* to the
    /// container and padding within is what makes paging exact — an item narrower than a
    /// page, with the difference made up by content margins, is what kept leaving cards
    /// off-centre with a sliver of the previous one showing.
    private var pageWidth: CGFloat {
        // A sane first frame before the measurement lands, rather than zero-width cards.
        carouselWidth > 0 ? carouselWidth : 360
    }

    /// Width available to a card once its page inset is taken off. Also used by the
    /// section columns, so the two line up down the page.
    private var cardWidth: CGFloat { max(pageWidth - cardInset * 2, 0) }

    /// Long enough to read a card, short enough that the carousel is visibly alive.
    private let cycleInterval: UInt64 = 4
    /// How long a deliberate swipe holds the timer off.
    private let cyclePauseAfterTouch: TimeInterval = 15

    /// Rows per column in a section. Three is what fits above the fold under a feature
    /// card, and is what the App Store uses.
    private let rowsPerColumn = 3

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.showsErrorState {
                    placeholder(
                        icon: "wifi.exclamationmark",
                        title: "Can't load hackathons",
                        message: viewModel.errorMessage ?? "Something went wrong."
                    )
                } else if viewModel.showsEmptyState {
                    placeholder(
                        icon: "trophy",
                        title: "Nothing listed right now",
                        message: "New hackathons are posted most weeks. Try again shortly."
                    )
                } else if viewModel.hackathons.isEmpty {
                    ProgressView()
                        .controlSize(.large)
                        .tint(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    catalogue
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                topBar
                    // Out of the way once the reader is reading. Height as well as opacity,
                    // or it would leave a gap where the bar used to be.
                    .opacity(headerHidden ? 0 : 1)
                    .frame(height: headerHidden ? 0 : nil)
                    .clipped()
                    .animation(.easeInOut(duration: 0.22), value: headerHidden)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Room lighting drawn from the feature card on screen, pooled around the
            // carousel and falling away to black over the list below it.
            .background(AmbientBackdrop(palette: palette, spread: .aroundTop))
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: HackathonSection.self) { section in
                sectionList(section)
            }
        }
        .sheet(item: $findingTeammatesFor) { hackathon in
            TeammatesSheet(hackathon: hackathon) { total in
                // Keeps the pill on the card in step with the sheet in front of it.
                viewModel.setReadyCount(total, for: hackathon)
            }
        }
        .sheet(item: $discussingHackathon) { hackathon in
            HackathonDiscussionSheet(externalId: hackathon.id, title: hackathon.title)
        }
        .task(id: ambientKey) {
            await refreshAmbient()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await cycleFeatured()
        }
        .task {
            viewModel.configure(
                apiClient: environment.apiClient,
                store: environment.userDefaultsStore
            )
            await viewModel.loadInitialIfNeeded()
        }
    }

    // MARK: - Chrome

    /// The feed's bar, drawn the same way here.
    ///
    /// Not a `toolbar`: on this OS every toolbar item gets its own glass background, which
    /// put a bubble behind the mark that the feed's hand-rolled bar does not have — and the
    /// toolbar sizes its content to its own rules, so the logo came out smaller too. The
    /// avatar, the mark and the wordmark are all the sizes FeedView uses, because the two
    /// tabs sitting next to each other is the whole point.
    private var topBar: some View {
        HStack(spacing: AppMetrics.s) {
            Button { onProfileTapped?() } label: {
                AvatarImageView(
                    avatar: environment.userDefaultsStore.avatarIndex.map(Avatar.init(index:))
                        ?? Avatar.forKey(appState.currentUser?.id ?? appState.currentUser?.email),
                    customImage: environment.profileImageStore.image,
                    size: 42
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Your profile")

            // A page label, not a heading. At 22 bold it was the same size as the section
            // headings below it and within 2pt of the wordmark beside it, so the bar read as
            // two titles arguing rather than one bar. The feed puts its section switcher in
            // this slot at about this weight, which is the consistency that matters.
            Text("Hackathons")
                .font(AppType.heading)
                .foregroundStyle(AppTheme.textPrimary)

            Spacer(minLength: AppMetrics.xs)

            HStack(spacing: AppMetrics.s) {
                // The logo artwork ships on an opaque black tile, which reads as a stray
                // square once the backdrop is lit — clipping to the circle the mark already
                // is hides it.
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
        // The page gutter, so the bar's avatar lines up with the chips and section headings
        // under it. It was at 16 against everything else's 20.
        .padding(.horizontal, AppMetrics.gutter)
        .padding(.top, AppMetrics.xs)
        .padding(.bottom, AppMetrics.s)
        // A hairline under the bar. The header and the filters used to run together as one
        // undifferentiated block of chrome; this is the cheapest thing that says where one
        // ends and the other begins, and it costs no vertical space.
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(AppTheme.borderSubtle)
                .frame(height: 1)
        }
    }

    // MARK: - Catalogue

    private var catalogue: some View {
        ScrollView {
            // Lazy so the load-more sentinel at the foot only runs when it is actually
            // reached, rather than firing the moment the page is built.
            LazyVStack(alignment: .leading, spacing: AppMetrics.sectionGap) {
                categoryBar

                featuredCarousel

                ForEach(viewModel.sections) { section in
                    sectionView(section)
                }

                footer
            }
            .padding(.top, AppMetrics.m)
            // Clears the floating tab bar. I previously assumed the shell's safeAreaInset
            // was enough and left 24pt here; in practice the bar still covered the last
            // rows at the bottom of the scroll, so the clearance is explicit.
            .padding(.bottom, AppMetrics.tabBarClearance)
        }
        // Content thins as it passes behind the bar rather than sliding under it at full
        // strength, which read as two things overlapping rather than one layered over
        // another.
        //
        // Much gentler than it was. The old ramp took content to 2% opacity over the last
        // 14% of the viewport, which did not merely soften the overlap — it erased the last
        // row of every section, so the thing nearest the bar was unreadable *and* the fade
        // was doing the job the bottom inset should have been doing. The inset now carries
        // the clearance and this only takes the edge off.
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.94),
                    .init(color: .black.opacity(0.55), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .scrollIndicators(.hidden)
        .refreshable { await viewModel.refresh() }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y > 40
        } action: { _, scrolled in
            headerHidden = scrolled
        }
    }

    /// The filter chips above the carousel. Horizontally scrolling, since the theme chips
    /// are derived from whatever the page loaded and there is no fixed number of them.
    private var categoryBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: AppMetrics.s) {
                ForEach(viewModel.categories) { category in
                    categoryChip(category)
                }
            }
        }
        // `contentMargins` rather than padding on the row: it insets both ends of the
        // scrollable content, so the last chip comes to rest a gutter clear of the screen
        // edge instead of against it.
        .contentMargins(.horizontal, AppMetrics.gutter, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func categoryChip(_ category: HackathonCategory) -> some View {
        let isSelected = category == viewModel.selectedCategory
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                viewModel.select(category)
            }
        } label: {
            HStack(spacing: AppMetrics.xs + 2) {
                Image(systemName: category.icon)
                    .font(AppType.glyphSmall)
                    .foregroundStyle(isSelected ? .black : category.tint)
                Text(category.title)
                    .font(AppType.button)
                    .foregroundStyle(isSelected ? .black : AppTheme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, AppMetrics.l)
            .frame(height: AppMetrics.controlHeight)
            // Both states are opaque. Unselected chips used to be `white.opacity(0.08)`,
            // which is a *translucent* fill: the ambient wash came straight through it, so
            // on a bright palette a chip and the page behind it were the same colour and the
            // row read as floating words. A solid control surface with a hairline border
            // keeps the boundary at every palette.
            .background {
                if isSelected {
                    Capsule().fill(.white)
                } else {
                    Capsule().fill(AppTheme.surfaceControl)
                        .overlay(Capsule().strokeBorder(AppTheme.borderStrong, lineWidth: 1))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(category.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// The feature cards. `contentMargins` rather than padding on the cards themselves —
    /// it insets the content while leaving the scroll view full width, which is what lets
    /// the next card peek in from the edge instead of being clipped away.
    private var featuredCarousel: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(viewModel.featured) { hackathon in
                    HackathonFeatureCardView(
                        hackathon: hackathon,
                        isLiked: viewModel.isLiked(hackathon),
                        readyCount: viewModel.readyCount(for: hackathon),
                        onToggleLike: { viewModel.toggleLike(hackathon) },
                        onOpenDetails: { openDetails(hackathon) },
                        onFindTeammates: { findingTeammatesFor = hackathon },
                        onOpenDiscussion: { discussingHackathon = hackathon }
                    )
                    .frame(width: cardWidth)
                    // The page is the whole width; the card sits inset within it, so one
                    // card fills the screen and nothing of its neighbours shows.
                    .frame(width: pageWidth)
                    .id(hackathon.id)
                }
            }
            .scrollTargetLayout()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { carouselWidth = $0 }
        // Paging, now that a page is exactly one screen wide: each swipe moves precisely one
        // container width, so a card can only ever land flush. viewAligned had to reconcile
        // an item width, a gap and content margins, and the arithmetic was never quite
        // right — cards drifted and the previous one stayed half on screen.
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $featuredID)
        .scrollIndicators(.hidden)
        .onChange(of: featuredID) { _, id in noteFeaturedChange(id) }
    }

    /// A titled run of listings, three to a column, paging sideways.
    private func sectionView(_ section: HackathonSection) -> some View {
        // The heading used to sit 2pt off the first row, close enough to read as part of it.
        VStack(alignment: .leading, spacing: AppMetrics.m) {
            sectionHeader(section)

            ScrollView(.horizontal) {
                LazyHStack(spacing: cardGap) {
                    ForEach(Array(columns(of: section).enumerated()), id: \.offset) { _, column in
                        VStack(spacing: 0) {
                            ForEach(Array(column.enumerated()), id: \.element.id) { position, hackathon in
                                if position > 0 {
                                    rowDivider
                                }
                                HackathonCompactRowView(
                                    hackathon: hackathon,
                                    isLiked: viewModel.isLiked(hackathon),
                                    readyCount: viewModel.readyCount(for: hackathon),
                                    onToggleLike: { viewModel.toggleLike(hackathon) },
                                    onOpenDetails: { openDetails(hackathon) },
                                    onFindTeammates: { findingTeammatesFor = hackathon },
                                    onOpenDiscussion: { discussingHackathon = hackathon }
                                )
                            }
                            // Short final columns keep the row heights of a full one
                            // instead of standing tall and dragging the section with them.
                            if column.count < rowsPerColumn {
                                Spacer(minLength: 0)
                            }
                        }
                        // The same measured width as a feature card, so the two rows line up
                        // down the page instead of each guessing separately.
                        .frame(width: cardWidth, alignment: .top)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, cardInset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
            .scrollIndicators(.hidden)
        }
    }

    /// The chevron only appears when there is more behind it than the section is showing,
    /// so it never promises a screen that turns out to be the same three rows.
    @ViewBuilder
    private func sectionHeader(_ section: HackathonSection) -> some View {
        if section.hackathons.count > rowsPerColumn {
            NavigationLink(value: section) {
                HStack(spacing: AppMetrics.xs) {
                    sectionTitle(section)
                    // Was 15 bold beside a 22pt title, which made it the loudest chevron in
                    // the app by some distance. Every other one is this size.
                    Image(systemName: "chevron.right")
                        .font(AppType.glyphSmall)
                        .foregroundStyle(AppTheme.textTertiary)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, AppMetrics.gutter)
        } else {
            HStack(spacing: AppMetrics.xs) {
                sectionTitle(section)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppMetrics.gutter)
        }
    }

    /// A step below the feature card's title, which is the page's one 22pt heading. At the
    /// same size the two competed and the page had no obvious starting point.
    private func sectionTitle(_ section: HackathonSection) -> some View {
        HStack(spacing: AppMetrics.s) {
            Circle()
                .fill(section.tint)
                .frame(width: 6, height: 6)
            Text(section.title)
                .font(AppType.sectionTitle)
                .foregroundStyle(AppTheme.textPrimary)
        }
    }

    /// The line between two rows.
    private var rowDivider: some View {
        Divider().overlay(AppTheme.border)
    }

    private func columns(of section: HackathonSection) -> [[Hackathon]] {
        stride(from: 0, to: section.hackathons.count, by: rowsPerColumn).map { start in
            Array(section.hackathons[start..<min(start + rowsPerColumn, section.hackathons.count)])
        }
    }

    /// The foot of the page: fetches the next batch when it is scrolled into view, and says
    /// so when there is nothing left to fetch.
    ///
    /// One container that is always present, rather than three mutually exclusive branches.
    /// The branching version swapped the sentinel out for a spinner the moment a load
    /// started and swapped it back when the load finished — a *new* view each time, whose
    /// `task` fired again immediately. Combined with a failure that left no record of
    /// itself, that was an unbounded request loop. Keeping one identity means the task
    /// re-runs only when its `id` genuinely changes.
    private var footer: some View {
        Group {
            if viewModel.isLoading {
                ProgressView()
                    .tint(AppTheme.textSecondary)
            } else if viewModel.pagingHalted && viewModel.canLoadMore {
                Button {
                    Task { await viewModel.retryPaging() }
                } label: {
                    Text(viewModel.errorMessage == nil ? "Load more" : "Try again")
                        .font(AppType.button)
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, AppMetrics.xl)
                        .frame(height: AppMetrics.controlHeight)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else if !viewModel.canLoadMore {
                Text("You're all caught up")
                    .font(AppType.caption)
                    .foregroundStyle(AppTheme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppMetrics.m)
        // Keyed on the count so reaching the foot again after a page lands asks for the
        // next one. `loadMore` itself declines once paging has halted, so a failure ends
        // the sequence instead of restarting it.
        .task(id: viewModel.hackathons.count) { await viewModel.loadMore() }
    }

    // MARK: - Section list

    /// Everything in a section, behind its chevron.
    private func sectionList(_ section: HackathonSection) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(section.hackathons.enumerated()), id: \.element.id) { position, hackathon in
                    if position > 0 {
                        rowDivider
                    }
                    HackathonCompactRowView(
                        hackathon: hackathon,
                        isLiked: viewModel.isLiked(hackathon),
                        readyCount: viewModel.readyCount(for: hackathon),
                        onToggleLike: { viewModel.toggleLike(hackathon) },
                        onOpenDetails: { openDetails(hackathon) },
                        onFindTeammates: { findingTeammatesFor = hackathon },
                        onOpenDiscussion: { discussingHackathon = hackathon }
                    )
                }
            }
            .padding(.horizontal, AppMetrics.gutter)
            .padding(.top, AppMetrics.l)
            .padding(.bottom, AppMetrics.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        // No carousel on this screen, so nothing for a wash to come from: plain black.
        .background(AppTheme.background)
        .navigationTitle(section.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Cycling the carousel

    /// Advances the feature carousel on its own, wrapping at the end.
    ///
    /// Yields to the reader rather than fighting them: any change of card the timer did not
    /// make is taken as a deliberate swipe, and cycling pauses for a while afterwards.
    /// Without that the carousel would drag itself away mid-read, which is the reason
    /// auto-advancing carousels are usually a mistake.
    private func cycleFeatured() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(cycleInterval))
            if Task.isCancelled { return }

            guard viewModel.featured.count > 1 else { continue }
            // Held back while a sheet is over the page, or the reader returns to find the
            // carousel somewhere else entirely.
            guard findingTeammatesFor == nil, discussingHackathon == nil else { continue }

            if let pausedUntil, Date() < pausedUntil { continue }

            let current = featuredID ?? viewModel.featured.first?.id
            guard let index = viewModel.featured.firstIndex(where: { $0.id == current }) else { continue }
            let next = viewModel.featured[(index + 1) % viewModel.featured.count].id

            autoAdvancedTo = next
            withAnimation(.easeInOut(duration: 0.5)) { featuredID = next }
        }
    }

    /// Distinguishes the reader's swipe from the timer's own advance.
    private func noteFeaturedChange(_ id: String?) {
        guard let id, id != autoAdvancedTo else { return }
        pausedUntil = Date().addingTimeInterval(cyclePauseAfterTouch)
    }

    // MARK: - Ambient

    /// Samples the feature card's artwork for the wash behind the page.
    ///
    /// The high-resolution rendition is tried first and the standard one second, for the
    /// same reason the card itself does: roughly a quarter of listings have no `large`
    /// variant and asking for one returns a 404, not a photo.
    private func refreshAmbient() async {
        guard let hackathon = currentFeatured else {
            palette = .neutral
            return
        }

        for case let url? in [hackathon.highResThumbnailURL, hackathon.thumbnailURL] {
            if let sampled = await ArticleImageStore.shared.palette(for: url) {
                palette = sampled
                return
            }
        }

        // Sampling comes back empty for a wordmark on white and for listings with no
        // artwork at all. Neutral is very nearly black, so falling back to it would read as
        // the ambient light being broken rather than absent — the listing's own brand
        // colours light the room instead.
        palette = AmbientPalette(primary: hackathon.sourceTint, secondary: hackathon.accentTint)
    }

    private var currentFeatured: Hackathon? {
        guard let featuredID else { return viewModel.featured.first }
        return viewModel.featured.first { $0.id == featuredID } ?? viewModel.featured.first
    }

    /// Keyed on the card the wash should be following, not on the scroll binding alone.
    ///
    /// `scrollPosition(id:)` leaves its binding nil until the reader actually scrolls, so a
    /// task keyed on `featuredID` never re-ran when the first page landed — the room stayed
    /// lit by `.neutral`, which is so close to black that it reads as the ambient light
    /// being broken rather than merely unset.
    private var ambientKey: String {
        currentFeatured?.id ?? "none"
    }

    // MARK: - Actions

    private func openDetails(_ hackathon: Hackathon) {
        guard let url = hackathon.eventURL else { return }
        openURL(url)
    }

    private func placeholder(icon: String, title: String, message: String) -> some View {
        VStack(spacing: AppMetrics.s + 2) {
            Image(systemName: icon)
                .font(AppType.glyphHero)
                .foregroundStyle(AppTheme.textTertiary)
            Text(title)
                .font(AppType.heading)
                .foregroundStyle(AppTheme.textPrimary)
            Text(message)
                .font(AppType.body)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppMetrics.xxl + AppMetrics.s)

            Button {
                Task { await viewModel.refresh() }
            } label: {
                Text("Try Again")
                    .font(AppType.button)
                    .foregroundStyle(AppTheme.textPrimary)
                    .padding(.horizontal, AppMetrics.xl)
                    .frame(height: AppMetrics.primaryHeight)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .contentShape(Capsule())
            }
            .padding(.top, AppMetrics.xs)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

