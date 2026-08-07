import SwiftUI

struct ArticleDetailView: View {
    let article: Article

    private var sentiment: ArticleSentiment {
        ArticleInsight.sentiment(for: article)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let imageURL = article.imageURL {
                    AsyncImage(url: imageURL) { phase in
                        if case .success(let image) = phase {
                            image.resizable().aspectRatio(contentMode: .fill)
                        } else {
                            AppTheme.surfaceRaised
                        }
                    }
                    .frame(height: 220)
                    .clipped()
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(article.sourceName ?? "News")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(AppTheme.textSecondary)

                        Text(sentiment.label)
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(sentiment.color)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(sentiment.color.opacity(0.15))
                            .clipShape(Capsule())
                    }

                    Text(article.title)
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(AppTheme.textPrimary)

                    if let author = article.author, !author.isEmpty {
                        Text("By \(author)")
                            .font(.footnote)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    Text(ArticleInsight.summary(for: article))
                        .font(.body)
                        .foregroundStyle(AppTheme.textPrimary)

                    if let url = article.articleURL {
                        Link("Read full article", destination: url)
                            .font(.subheadline)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.background)
        .navigationTitle("Article")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: article.articleURL ?? URL(string: article.url)!, subject: Text(article.title))
            }
        }
    }
}

#Preview {
    NavigationStack {
        ArticleDetailView(
            article: Article(
                id: "preview",
                title: "Sample headline about something interesting",
                description: "A short summary of the article contents goes here for preview purposes.",
                url: "https://example.com",
                urlToImage: nil,
                sourceName: "Example News",
                author: "Jane Doe",
                publishedAt: "2026-07-25T10:00:00Z",
                savedAt: nil
            )
        )
    }
    .preferredColorScheme(.dark)
}
