import SwiftUI

/// Hackathons, as one large card at a time on a vertical swipe deck.
///
/// The list layout is kept behind the existing toolbar toggle for scanning, but the deck is
/// what the page opens on: only one hackathon is readable at a time, with the next two
/// hinted behind it.
struct HackathonsView: View {
    enum Layout: Hashable {
        case deck
        case list
    }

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
    @State private var layout: Layout = .deck
    /// Position in the deck. Held here rather than in the deck so it survives the view
    /// model publishing a new page underneath it.
    @State private var index = 0
    @State private var showingLiked = false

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
                    switch layout {
                    case .deck: deck
                    case .list: list
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background)
            .navigationTitle("Hackathons")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { layoutToggle }
                ToolbarItem(placement: .topBarTrailing) { likedButton }
            }
        }
        .sheet(isPresented: $showingLiked) {
            LikedHackathonsSheet(hackathons: viewModel.liked)
        }
        .task {
            viewModel.configure(
                apiClient: environment.apiClient,
                store: environment.userDefaultsStore
            )
            await viewModel.loadInitialIfNeeded()
        }
        .onChange(of: viewModel.hackathons.count) { _, count in
            // A refresh can shorten the list under the reader; keep the index inside it.
            if index >= count { index = max(0, count - 1) }
        }
    }

    // MARK: - Chrome

    private var layoutToggle: some View {
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                layout = layout == .deck ? .list : .deck
            }
        } label: {
            Image(systemName: layout == .deck ? "list.bullet" : "rectangle.stack.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(width: 34, height: 30)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(layout == .deck ? "Show as list" : "Show as cards")
    }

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

    // MARK: - Deck

    private var deck: some View {
        VStack(spacing: 0) {
            HackathonDeckView(
                hackathons: viewModel.hackathons,
                index: $index,
                isLiked: viewModel.isLiked,
                onToggleLike: viewModel.toggleLike,
                onOpenDetails: openDetails,
                onReachIndex: { reached in
                    Task { await viewModel.loadMoreIfNeeded(reachedIndex: reached) }
                }
            )
            .padding(.horizontal, 20)
            .padding(.top, 4)

            footer
                .frame(height: 34)
                // Clears the floating tab bar.
                .padding(.bottom, 92)
        }
    }

    /// Position in the deck, and the end of it. Quiet enough not to compete with the card.
    @ViewBuilder
    private var footer: some View {
        if index >= viewModel.hackathons.count - 1 && !viewModel.isLoading {
            Text("You're all caught up")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.textTertiary)
        } else {
            Text("\(min(index + 1, viewModel.hackathons.count)) of \(viewModel.hackathons.count)")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.textTertiary)
                .monospacedDigit()
        }
    }

    // MARK: - List

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(Array(viewModel.hackathons.enumerated()), id: \.element.id) { position, hackathon in
                    HackathonRowView(
                        hackathon: hackathon,
                        isLiked: viewModel.isLiked(hackathon)
                    ) {
                        openDetails(hackathon)
                    }
                    .task { await viewModel.loadMoreIfNeeded(reachedIndex: position) }
                }

                if viewModel.isLoading {
                    ProgressView()
                        .tint(AppTheme.textSecondary)
                        .padding(.vertical, 16)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .scrollIndicators(.hidden)
        .refreshable { await viewModel.refresh() }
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

/// One listing in the list layout: artwork on the left, the facts beside it.
private struct HackathonRowView: View {
    let hackathon: Hackathon
    let isLiked: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 14) {
                artwork

                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Text(hackathon.source.uppercased())
                            .font(.system(size: 9, weight: .heavy))
                            .tracking(0.4)
                            .foregroundStyle(hackathon.sourceTint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(hackathon.sourceTint.opacity(0.18), in: Capsule())

                        if hackathon.isOpen {
                            Text("OPEN")
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(AppTheme.signalGood, in: Capsule())
                        }

                        Spacer(minLength: 0)

                        if isLiked {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(AppTheme.signalBad)
                        }
                    }

                    Text(hackathon.title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        if !hackathon.dates.isEmpty {
                            meta(icon: "calendar", text: hackathon.dates, tint: AppTheme.textSecondary)
                        }
                        meta(
                            icon: hackathon.isOnline ? "globe" : "mappin.and.ellipse",
                            text: hackathon.location,
                            tint: hackathon.isOnline ? AppTheme.signalLive : AppTheme.textSecondary
                        )
                    }

                    if let prize = hackathon.prize {
                        Text(prize)
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundStyle(Color(hex: 0xFFC85C))
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AppTheme.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var artwork: some View {
        Color.clear
            .overlay {
                AsyncImage(url: hackathon.highResThumbnailURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    case .failure:
                        AsyncImage(url: hackathon.thumbnailURL) { fallback in
                            fallback.resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                        } placeholder: {
                            AppTheme.surfaceRaised
                        }
                    default:
                        AppTheme.surfaceRaised
                    }
                }
            }
            .frame(width: 78, height: 78)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func meta(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
    }
}

/// Everything the reader has liked, so they can get back to it.
private struct LikedHackathonsSheet: View {
    let hackathons: [Hackathon]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Group {
                if hackathons.isEmpty {
                    Text("Nothing liked yet.")
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(hackathons) { hackathon in
                        Button {
                            if let url = hackathon.eventURL { openURL(url) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(hackathon.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text("\(hackathon.dates) · \(hackathon.location)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(AppTheme.textTertiary)
                            }
                        }
                        .listRowBackground(AppTheme.surface)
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
            }
        }
        .preferredColorScheme(.dark)
    }
}
