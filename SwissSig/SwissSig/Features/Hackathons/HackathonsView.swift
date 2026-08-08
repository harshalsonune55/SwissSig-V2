import SwiftUI

/// Hackathons, laid out the way the App Store lays out apps: a horizontally paging row of
/// feature cards for the listings worth stopping on, then the rest grouped by how soon
/// they close.
///
/// This replaced a vertical swipe deck. The deck showed one card at a time and gave no
/// sense of what else was there, which is the wrong shape for a catalogue people scan for
/// a deadline — you cannot compare two hackathons you can't see at once.
struct HackathonsView: View {
    @EnvironmentObject private var environment: AppEnvironment

    /// One observed path, whether the model is made here or handed in.
    ///
    /// This was previously two properties — a `@StateObject` for normal use and a plain
    /// `let` for injection — and the injected one published nothing, so a liked card never
    /// redrew. Seeding the `StateObject` instead keeps previews and diagnostics on exactly
    /// the same observation the app uses.
    @StateObject private var viewModel: HackathonsViewModel

    init(viewModel: HackathonsViewModel? = nil) {
        _viewModel = StateObject(wrappedValue: viewModel ?? HackathonsViewModel())
    }

    @Environment(\.openURL) private var openURL
    @State private var showingLiked = false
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
    /// The carousel's own width, measured rather than inferred.
    @State private var carouselWidth: CGFloat = 0

    /// Inset either side of a feature card, and the gap between two of them.
    private let cardInset: CGFloat = 20
    private let cardGap: CGFloat = 12

    /// Explicit, from a measured container.
    ///
    /// `containerRelativeFrame` was doing this before, and what "the container" meant to it
    /// alongside `contentMargins` was ambiguous enough that cards kept settling off-centre.
    /// Measuring the scroll view and stating the width outright removes the guesswork.
    private var cardWidth: CGFloat {
        // A sane first frame before the measurement lands, rather than zero-width cards.
        guard carouselWidth > 0 else { return 320 }
        return max(carouselWidth - cardInset * 2, 0)
    }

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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Room lighting drawn from the feature card on screen, pooled around the
            // carousel and falling away to black over the list below it.
            .background(AmbientBackdrop(palette: palette, spread: .aroundTop))
            .navigationTitle("Hackathons")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { likedButton }
            }
            .navigationDestination(for: HackathonSection.self) { section in
                sectionList(section)
            }
        }
        .sheet(isPresented: $showingLiked) {
            LikedHackathonsSheet(viewModel: viewModel)
        }
        .sheet(item: $findingTeammatesFor) { hackathon in
            TeammatesSheet(hackathon: hackathon)
        }
        .sheet(item: $discussingHackathon) { hackathon in
            HackathonDiscussionSheet(hackathon: hackathon)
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

    private var likedButton: some View {
        Button {
            showingLiked = true
        } label: {
            Label("\(viewModel.likedCount)", systemImage: "heart.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.signalBad)
        }
        .opacity(viewModel.likedCount > 0 ? 1 : 0)
        .disabled(viewModel.likedCount == 0)
        .accessibilityLabel("\(viewModel.likedCount) liked hackathons")
    }

    // MARK: - Catalogue

    private var catalogue: some View {
        ScrollView {
            // Lazy so the load-more sentinel at the foot only runs when it is actually
            // reached, rather than firing the moment the page is built.
            LazyVStack(alignment: .leading, spacing: 30) {
                categoryBar

                featuredCarousel

                ForEach(viewModel.sections) { section in
                    sectionView(section)
                }

                footer
            }
            .padding(.top, 8)
            // Clears the floating tab bar. I previously assumed the shell's safeAreaInset
            // was enough and left 24pt here; in practice the bar still covered the last
            // rows at the bottom of the scroll, so the clearance is explicit.
            .padding(.bottom, 96)
        }
        .scrollIndicators(.hidden)
        .refreshable { await viewModel.refresh() }
    }

    /// The filter chips above the carousel. Horizontally scrolling, since the theme chips
    /// are derived from whatever the page loaded and there is no fixed number of them.
    private var categoryBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(viewModel.categories) { category in
                    categoryChip(category)
                }
            }
            .padding(.horizontal, 20)
        }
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
            HStack(spacing: 7) {
                Image(systemName: category.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? .black : category.tint)
                Text(category.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isSelected ? .black : AppTheme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            // Selected is a solid fill so it reads at a glance; the rest are glass, which
            // lets the ambient wash through the way the rest of the page does.
            .background {
                if isSelected {
                    Capsule().fill(.white)
                } else {
                    Capsule().fill(.white.opacity(0.08))
                        .overlay(Capsule().stroke(.white.opacity(0.15), lineWidth: 1))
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
            LazyHStack(alignment: .top, spacing: cardGap) {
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
                    .id(hackathon.id)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, cardInset, for: .scrollContent)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { carouselWidth = $0 }
        // `alwaysByOne` rather than plain `viewAligned`: without it a firm swipe carries
        // past several cards and settles wherever the deceleration happens to end, which is
        // what left a card sitting off-centre with its title pushed to one side. One card
        // per gesture means every gesture ends on a card, squarely.
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        // Centre rather than the default leading edge, so the timer's programmatic scroll
        // settles in exactly the place a manual swipe does. The two agree anyway while the
        // margins are equal, but relying on that would break the day they aren't.
        .scrollPosition(id: $featuredID, anchor: .center)
        .scrollIndicators(.hidden)
        .onChange(of: featuredID) { _, id in noteFeaturedChange(id) }
    }

    /// A titled run of listings, three to a column, paging sideways.
    private func sectionView(_ section: HackathonSection) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionHeader(section)

            ScrollView(.horizontal) {
                LazyHStack(spacing: cardGap) {
                    ForEach(Array(columns(of: section).enumerated()), id: \.offset) { _, column in
                        VStack(spacing: 0) {
                            ForEach(Array(column.enumerated()), id: \.element.id) { position, hackathon in
                                if position > 0 {
                                    Divider().overlay(AppTheme.border)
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
                HStack(spacing: 3) {
                    sectionTitle(section)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppTheme.textTertiary)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
        } else {
            HStack(spacing: 3) {
                sectionTitle(section)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
        }
    }

    private func sectionTitle(_ section: HackathonSection) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(section.tint)
                .frame(width: 7, height: 7)
            Text(section.title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
        }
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
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, 24)
                        .frame(height: 40)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else if !viewModel.canLoadMore {
                Text("You're all caught up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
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
                        Divider().overlay(AppTheme.border)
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
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .scrollIndicators(.hidden)
        .background(AmbientBackdrop(palette: palette))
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
            guard findingTeammatesFor == nil, discussingHackathon == nil, !showingLiked else { continue }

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
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 48))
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
                Text("Try Again")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .padding(.horizontal, 28)
                    .frame(height: 46)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .contentShape(Capsule())
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Everything the reader has liked, so they can get back to it — or take it off the list.
///
/// Observes the model rather than taking a snapshot array, so a row deleted here leaves
/// the list immediately instead of waiting for the sheet to be reopened.
private struct LikedHackathonsSheet: View {
    @ObservedObject var viewModel: HackathonsViewModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.liked.isEmpty {
                    Text("Nothing liked yet.")
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(viewModel.liked) { hackathon in
                            row(for: hackathon)
                        }
                        .onDelete { offsets in
                            withAnimation { viewModel.unlikeLiked(at: offsets) }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(AppTheme.background)
            .navigationTitle("Liked")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if !viewModel.liked.isEmpty { EditButton() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func row(for hackathon: Hackathon) -> some View {
        Button {
            if let url = hackathon.eventURL { openURL(url) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(hackathon.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(hackathon.rowSubtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.textTertiary)
            }
        }
        .listRowBackground(AppTheme.surface)
        // Swipe is the fast path; `onDelete` above covers the same thing in edit mode for
        // anyone who doesn't reach for it.
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                withAnimation { viewModel.unlike(hackathon) }
            } label: {
                Label("Remove", systemImage: "trash")
            }
        }
        .contextMenu {
            Button(role: .destructive) {
                withAnimation { viewModel.unlike(hackathon) }
            } label: {
                Label("Remove from liked", systemImage: "heart.slash")
            }
        }
    }
}
