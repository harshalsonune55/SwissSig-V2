import Foundation

struct MyProfileResponseDTO: Decodable {
    let profile: MyProfile
}

struct TeammateProfileResponseDTO: Decodable {
    let profile: TeammateProfile
}

/// The profile form's contents on their way to the server.
///
/// Every field is sent on every save, including the ones the reader cleared, because the
/// server replaces the row wholesale. Sending only what changed would make clearing a field
/// indistinguishable from leaving it alone.
struct SaveProfileRequest: Encodable {
    let displayName: String
    let headline: String?
    let college: String?
    let bio: String?
    let achievements: [String]
    let specialities: [String]
    let contactEmail: String?
    let whatsapp: String?
    let instagram: String?
    let avatarIndex: Int?
}
