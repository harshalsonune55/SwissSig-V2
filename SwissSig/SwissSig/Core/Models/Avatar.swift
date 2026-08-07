import Foundation

/// The illustrated avatar set shipped in the asset catalog. A reader is assigned one
/// deterministically from their account, so the same person always gets the same face
/// on every device without needing to store a choice server-side.
struct Avatar: Identifiable, Hashable {
    let index: Int

    var id: Int { index }
    var assetName: String { "Avatar\(index)" }

    static let count = 9

    static let all: [Avatar] = (1...count).map { Avatar(index: $0) }

    static let fallback = Avatar(index: 5)

    /// Stable across launches and platforms: Swift's `hashValue` is seeded per process,
    /// so a hand-rolled FNV-1a hash is used instead.
    static func forKey(_ key: String?) -> Avatar {
        guard let key, !key.isEmpty else { return fallback }
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return Avatar(index: Int(hash % UInt64(count)) + 1)
    }
}
