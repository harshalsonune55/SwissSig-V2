import SwiftUI

struct SavedArticleRow: View {
    let article: Article

    private var sentiment: ArticleSentiment {
        ArticleInsight.sentiment(for: article)
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let imageURL = article.imageURL {
                    AsyncImage(url: imageURL) { phase in
                        if case .success(let image) = phase {
                            image.resizable().aspectRatio(contentMode: .fill)
                        } else {
                            AppTheme.surfaceRaised
                        }
                    }
                } else {
                    AppTheme.surfaceRaised
                        .overlay(Image(systemName: "newspaper").foregroundStyle(AppTheme.textTertiary))
                }
            }
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(article.title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(article.sourceName ?? "News")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                    Text(sentiment.label)
                        .font(.caption2)
                        .fontWeight(.bold)
                        .foregroundStyle(sentiment.color)
                }
            }

            Spacer()

            ShareLink(item: article.articleURL ?? URL(string: article.url)!, subject: Text(article.title)) {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
        .listRowBackground(AppTheme.background)
    }
}
