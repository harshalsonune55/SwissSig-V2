import SwiftUI

struct DislikedView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel = SavedListViewModel(direction: .dislike)

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.articles.isEmpty && !viewModel.isLoading {
                    ContentUnavailableView(
                        "No disliked articles yet",
                        systemImage: "hand.thumbsdown",
                        description: Text("Swipe right on a story in Feed to save it here.")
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
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background)
            .navigationTitle("Disliked")
            .navigationDestination(for: Article.self) { article in
                ArticleDetailView(article: article)
            }
            .task {
                viewModel.configure(apiClient: environment.apiClient, cache: environment.savedArticlesCache)
                await viewModel.load()
            }
            .refreshable {
                await viewModel.load()
            }
        }
    }
}

#Preview {
    let environment = AppEnvironment()
    DislikedView()
        .environmentObject(environment)
        .preferredColorScheme(.dark)
}
