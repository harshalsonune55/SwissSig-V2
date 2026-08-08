import SwiftUI

/// Everything the reader has kept, split by what kind of thing it is.
///
/// Hackathons and stories were saved through different paths and read back from different
/// places — hackathons only from the hackathons tab, and only for as long as that tab had
/// them in memory. One tab with two compartments is where a reader looks for either.
struct LikedView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel = SavedListViewModel(direction: .like)

    @State private var compartment: Compartment = .hackathons
    @State private var likedHackathons: [Hackathon] = []

    private enum Compartment: String, CaseIterable {
        case hackathons = "Hackathons"
        case news = "News"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $compartment) {
                    ForEach(Compartment.allCases, id: \.self) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)

                Divider().overlay(AppTheme.border)

                switch compartment {
                case .hackathons: hackathonsList
                case .news: newsList
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background)
            .navigationTitle("Liked")
            .navigationDestination(for: Article.self) { article in
                ArticleDetailView(article: article)
            }
            .task {
                viewModel.configure(apiClient: environment.apiClient, cache: environment.savedArticlesCache)
                likedHackathons = environment.userDefaultsStore.likedHackathons
                await viewModel.load()
            }
        }
    }

    // MARK: - Hackathons

    @ViewBuilder
    private var hackathonsList: some View {
        if likedHackathons.isEmpty {
            ContentUnavailableView(
                "No liked hackathons yet",
                systemImage: "trophy",
                description: Text("Tap the heart on a hackathon to keep it here.")
            )
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(likedHackathons.enumerated()), id: \.element.id) { position, hackathon in
                        if position > 0 { Divider().overlay(AppTheme.border) }
                        HackathonCompactRowView(
                            hackathon: hackathon,
                            isLiked: true,
                            onToggleLike: { unlike(hackathon) },
                            onOpenDetails: { open(hackathon) }
                        )
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { unlike(hackathon) } label: {
                                Label("Remove", systemImage: "heart.slash")
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 96)
            }
            .scrollIndicators(.hidden)
            .refreshable { likedHackathons = environment.userDefaultsStore.likedHackathons }
        }
    }

    private func unlike(_ hackathon: Hackathon) {
        withAnimation {
            likedHackathons.removeAll { $0.id == hackathon.id }
        }
        environment.userDefaultsStore.likedHackathons.removeAll { $0.id == hackathon.id }
    }

    private func open(_ hackathon: Hackathon) {
        guard let url = hackathon.eventURL else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - News

    @ViewBuilder
    private var newsList: some View {
        if viewModel.articles.isEmpty && !viewModel.isLoading {
            ContentUnavailableView(
                "No liked articles yet",
                systemImage: "heart",
                description: Text("Swipe left on a story in News to save it here.")
            )
        } else {
            List {
                ForEach(viewModel.articles) { article in
                    NavigationLink(value: article) {
                        SavedArticleRow(article: article)
                    }
                }
                .onDelete { offsets in
                    offsets.map { viewModel.articles[$0] }.forEach(viewModel.delete)
                }
            }
            .scrollContentBackground(.hidden)
            .refreshable { await viewModel.load() }
        }
    }
}
