import SwiftUI

struct LikedView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var viewModel = SavedListViewModel(direction: .like)

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.articles.isEmpty && !viewModel.isLoading {
                    ContentUnavailableView(
                        "No liked articles yet",
                        systemImage: "heart",
                        description: Text("Swipe left on a story in Feed to save it here.")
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
            .navigationTitle("Liked")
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
    LikedView()
        .environmentObject(environment)
        .preferredColorScheme(.dark)
}
