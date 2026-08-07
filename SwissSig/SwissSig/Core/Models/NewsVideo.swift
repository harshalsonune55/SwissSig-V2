import Foundation

/// A vertical news clip — a YouTube Short published by one of the regional broadcasters
/// in the backend's video catalogue.
///
/// Deliberately separate from `Article`: this is watched rather than read, it has no
/// headline photo to lead a card with, and the thing the player needs is the bare video
/// id rather than a page URL.
struct NewsVideo: Codable, Identifiable, Hashable {
    let id: String
    /// YouTube's 11-character id, handed to the embedded player.
    let videoId: String
    let title: String
    let description: String?
    let url: String
    let thumbnailUrl: String?
    let publisher: String
    let channelUrl: String?
    let country: String?
    let region: String
    let publishedAt: String

    var thumbnailURL: URL? {
        guard let thumbnailUrl else { return nil }
        return URL(string: thumbnailUrl)
    }

    /// The Short's own **portrait** poster: 1080×1920, and the exact frame the clip opens
    /// on. Worth deriving rather than using the `thumbnailUrl` the feed supplies, which is
    /// `hqdefault` — a 480×360 letterbox of a vertical frame, and unusable as anything but
    /// a colour wash.
    var portraitPosterURL: URL? {
        URL(string: "https://i.ytimg.com/vi/\(videoId)/oar2.jpg")
    }

    /// A ~2 KB, 120×90 stand-in. One round trip, so it lands almost immediately and gives
    /// the reader a picture to look at while the real poster and the player arrive.
    var lowResPosterURL: URL? {
        URL(string: "https://i.ytimg.com/vi/\(videoId)/default.jpg")
    }

    var watchURL: URL? {
        URL(string: url)
    }

    /// Human-readable form of the catalogue's region slug, shown as a badge so a clip's
    /// provenance is visible without knowing the broadcaster.
    var regionLabel: String {
        switch region {
        case "middle-east": return "Middle East"
        case "americas": return "Americas"
        case "europe": return "Europe"
        case "asia": return "Asia"
        case "oceania": return "Oceania"
        case "africa": return "Africa"
        default: return "World"
        }
    }

    /// Saving a clip puts it in the same Liked list as a saved article, so the reader has
    /// one place their kept stories live rather than two parallel ones. The thumbnail
    /// stands in for the headline photo, which is what `SavedArticleRow` draws.
    var asArticle: Article {
        Article(
            id: id,
            title: title,
            description: description,
            url: url,
            urlToImage: thumbnailUrl,
            sourceName: publisher,
            author: nil,
            publishedAt: publishedAt,
            savedAt: nil
        )
    }
}
