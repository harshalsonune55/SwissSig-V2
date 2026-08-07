import Foundation

/// A broadcaster shown on the onboarding sphere.
struct Newsroom: Codable, Identifiable, Hashable {
    let id: String
    let publisher: String
    /// Short typographic mark, shown until the logo image arrives and whenever it cannot
    /// be reached at all.
    let mark: String
    let region: String
    let country: String?
    /// The channel's own picture, served from YouTube's CDN. Nil when the backend could
    /// not read it, in which case the mark stands in.
    let logoUrl: String?

    var logoURL: URL? {
        guard let logoUrl else { return nil }
        return URL(string: logoUrl)
    }
}

struct NewsroomsResponseDTO: Decodable {
    let newsrooms: [Newsroom]
}
