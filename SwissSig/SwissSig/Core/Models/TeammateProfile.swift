import Foundation

/// Someone else, as seen while looking for people to team up with.
///
/// Note what is *not* here: an email address. `User` carries one because it is the account
/// record; this is the public face of a person and must never become a way to harvest
/// addresses. Contact details arrive only inside `contact`, and only once connected.
struct TeammateProfile: Codable, Identifiable, Hashable {
    /// The user's id, which is also the route key for fetching this profile.
    let id: String
    let displayName: String
    let avatarIndex: Int?
    let headline: String?
    let college: String?
    let bio: String?
    let achievements: [String]
    let specialities: [String]
    /// Decided by the server for the hackathon being viewed — connections are per-hackathon,
    /// so the same person can be "connected" on one listing and "none" on another. Never
    /// inferred on the client.
    let connectionState: String
    /// Present only when the two of you are connected for this hackathon. Absence is the
    /// signal, which is why the server omits the key entirely rather than sending nulls.
    let contact: ContactDetails?
    /// What they wrote when they marked themselves ready, if anything.
    let readyNote: String?

    /// Falls back to a face derived from the id, so a profile without a chosen avatar is
    /// still distinctive and still stable across devices.
    var avatar: Avatar {
        avatarIndex.map(Avatar.init(index:)) ?? Avatar.forKey(id)
    }

    var state: ConnectionState { ConnectionState(rawValue: connectionState) ?? .none }
    var isConnected: Bool { state == .connected }
}

/// Mirrors the server's `connectionState` string. Unknown values decode to `.none` rather
/// than failing, so an older build meets a newer server without the roster breaking.
enum ConnectionState: String {
    case none
    case pendingOutgoing = "pending_outgoing"
    case pendingIncoming = "pending_incoming"
    case connected
}

/// How to reach someone who accepted your request. Every field is optional because people
/// fill in what they want to.
struct ContactDetails: Codable, Hashable {
    let email: String?
    let whatsapp: String?
    let instagram: String?

    var hasAny: Bool { email != nil || whatsapp != nil || instagram != nil }

    /// wa.me wants digits only — no plus, no spaces, no dashes.
    var whatsappURL: URL? {
        guard let whatsapp else { return nil }
        let digits = whatsapp.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        return URL(string: "https://wa.me/\(digits)")
    }

    var instagramURL: URL? {
        guard let instagram else { return nil }
        let handle = instagram.hasPrefix("@") ? String(instagram.dropFirst()) : instagram
        guard !handle.isEmpty else { return nil }
        return URL(string: "https://instagram.com/\(handle)")
    }

    var mailtoURL: URL? {
        guard let email else { return nil }
        return URL(string: "mailto:\(email)")
    }
}

/// The caller's own profile. Contact is always present — it is theirs to see.
struct MyProfile: Codable, Hashable {
    let id: String
    var displayName: String
    var avatarIndex: Int?
    var headline: String?
    var college: String?
    var bio: String?
    var achievements: [String]
    var specialities: [String]
    var contact: ContactDetails
    /// Whether this is filled in enough to appear on a hackathon's roster. The server owns
    /// this rule; the client only reports it.
    let isDiscoverable: Bool

    var avatar: Avatar {
        avatarIndex.map(Avatar.init(index:)) ?? Avatar.forKey(id)
    }
}
