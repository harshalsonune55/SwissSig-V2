import Foundation

struct AuthToken: Codable {
    let accessToken: String
    let expiresIn: TimeInterval
    let issuedAt: Date

    init(accessToken: String, expiresIn: TimeInterval, issuedAt: Date = Date()) {
        self.accessToken = accessToken
        self.expiresIn = expiresIn
        self.issuedAt = issuedAt
    }

    var isExpired: Bool {
        Date() >= issuedAt.addingTimeInterval(expiresIn)
    }
}
