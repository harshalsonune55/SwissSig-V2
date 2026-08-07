import Foundation
import Combine

/// Supplies the onboarding sphere with the newsrooms and their logos.
///
/// Fetched rather than bundled: the logos are the broadcasters' own trademarked marks, and
/// serving them from the channel they belong to keeps the app a referrer rather than a
/// republisher — as well as staying right when a newsroom rebrands.
///
/// The endpoint is unauthenticated because this runs before anyone has an account, and the
/// last good answer is kept on disk so a first launch without signal still shows something
/// rather than an empty sky.
@MainActor
final class NewsroomDirectory: ObservableObject {
    @Published private(set) var newsrooms: [Newsroom] = []

    private let cacheURL: URL
    private var didLoad = false

    init(fileName: String = "newsrooms.json") {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        self.cacheURL = (caches ?? FileManager.default.temporaryDirectory).appendingPathComponent(fileName)
        newsrooms = Self.readCache(at: cacheURL) ?? Newsroom.builtIn
    }

    func loadIfNeeded(baseURL: URL) async {
        guard !didLoad else { return }
        didLoad = true

        var request = URLRequest(url: baseURL.appendingPathComponent("/api/newsrooms"))
        request.timeoutInterval = 8

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return }

            let decoded = try JSONDecoder().decode(NewsroomsResponseDTO.self, from: data)
            guard !decoded.newsrooms.isEmpty else { return }

            newsrooms = decoded.newsrooms
            try? data.write(to: cacheURL, options: .atomic)
        } catch {
            // The built-in list is already on screen; a failed refresh changes nothing the
            // reader can see, and onboarding must never wait on the network.
        }
    }

    private static func readCache(at url: URL) -> [Newsroom]? {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(NewsroomsResponseDTO.self, from: data),
              !decoded.newsrooms.isEmpty
        else { return nil }
        return decoded.newsrooms
    }
}

extension Newsroom {
    /// Shown on the very first launch, before the logo list has been fetched. Marks only —
    /// the logos arrive a moment later and swap in.
    static let builtIn: [Newsroom] = [
        ("BBCNews", "BBC News", "BBC", "world"),
        ("aljazeeraenglish", "Al Jazeera English", "AJ", "world"),
        ("dwnews", "DW News", "DW", "world"),
        ("France24_en", "FRANCE 24 English", "F24", "world"),
        ("Reuters", "Reuters", "REUTERS", "world"),
        ("guardiannews", "The Guardian", "TG", "world"),
        ("CNBC", "CNBC", "CNBC", "world"),
        ("markets", "Bloomberg Television", "BT", "world"),
        ("africanews", "Africanews", "AFRICA", "africa"),
        ("NBCNews", "NBC News", "NBC", "americas"),
        ("ABCNews", "ABC News", "ABC", "americas"),
        ("CBSNews", "CBS News", "CBS", "americas"),
        ("FoxNews", "Fox News", "FOX", "americas"),
        ("NPR", "NPR", "NPR", "americas"),
        ("CBCNews", "CBC News", "CBC", "americas"),
        ("globalnews", "Global News", "GN", "americas"),
        ("SkyNews", "Sky News", "SKY", "europe"),
        ("itvnews", "ITV News", "ITV", "europe"),
        ("telegraph", "The Telegraph", "TT", "europe"),
        ("srfnews", "SRF News", "SRF", "europe"),
        ("swissinfo", "SWI swissinfo.ch", "SWI", "europe"),
        ("euronews", "euronews", "EURONEW", "europe"),
        ("tagesschau", "tagesschau", "TAGESSC", "europe"),
        ("franceinfo", "franceinfo", "FRANCEI", "europe"),
        ("KhaleejTimes", "Khaleej Times", "KT", "middle-east"),
        ("thenationalnews", "The National", "TN", "middle-east"),
        ("DubaiEye1038", "Dubai Eye 103.8", "DE", "middle-east"),
        ("AlArabiyaEnglish", "Al Arabiya English", "AAE", "middle-east"),
        ("NDTV", "NDTV", "NDTV", "asia"),
        ("IndiaToday", "India Today", "IT", "asia"),
        ("WION", "WION", "WION", "asia"),
        ("htdigital", "Hindustan Times", "HT", "asia"),
        ("Firstpost", "Firstpost", "FIRSTPO", "asia"),
        ("ChannelNewsAsia", "CNA", "CNA", "asia"),
        ("nhkworldjapan", "NHK WORLD-JAPAN", "NHK", "asia"),
        ("abcnewsaustralia", "ABC News (Australia)", "ABC", "oceania"),
        ("9NewsAUS", "9 News Australia", "9", "oceania"),
    ].map { Newsroom(id: $0.0, publisher: $0.1, mark: $0.2, region: $0.3, country: nil, logoUrl: nil) }
}
