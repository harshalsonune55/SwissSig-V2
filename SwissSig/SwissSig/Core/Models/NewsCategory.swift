import Foundation

/// Chip labels shown in the feed's category filter row.
///
/// Every chip here maps to a topic the backend can genuinely separate. The earlier list
/// offered Markets, Economy and Money as three chips that all resolved to the same
/// upstream "business" category, so switching between them returned identical stories —
/// which read as a broken feed. These are the real divisions.
struct NewsCategory: Identifiable, Hashable {
    let label: String
    /// Topic sent to the backend. Nil is only used by "Local", which is resolved from
    /// the reader's country instead of a subject.
    let topic: String

    var id: String { label }

    static let all: [NewsCategory] = [
        NewsCategory(label: "Top", topic: "top"),
        NewsCategory(label: "Business", topic: "business"),
        NewsCategory(label: "Technology", topic: "technology"),
        NewsCategory(label: "Crypto", topic: "crypto"),
        NewsCategory(label: "World", topic: "world"),
        NewsCategory(label: "Science", topic: "science"),
        NewsCategory(label: "Local", topic: "local"),
    ]

    /// "Local" only makes sense once a country is known; without one it would repeat Top.
    static func available(hasCountry: Bool) -> [NewsCategory] {
        hasCountry ? all : all.filter { $0.topic != "local" }
    }
}
