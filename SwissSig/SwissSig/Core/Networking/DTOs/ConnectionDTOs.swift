import Foundation

struct SendConnectionRequest: Encodable {
    let recipientId: String
    let externalId: String
    let message: String?
}

/// "created" for a new request, "existing" when one was already open, "connected" when the
/// other person had already asked and this completed the handshake.
struct SendConnectionResponseDTO: Decodable {
    let status: String
}

struct ConnectionRequestListResponseDTO: Decodable {
    let requests: [ConnectionRequestItem]
    let page: Int
    let pageSize: Int
    let total: Int
    let hasMore: Bool?
}

struct ConnectionListResponseDTO: Decodable {
    let connections: [TeammateConnection]
    let page: Int
    let pageSize: Int
    let total: Int
    let hasMore: Bool?
}

struct PendingCountResponseDTO: Decodable {
    let pending: Int
}

struct RequestActionResponseDTO: Decodable {
    let accepted: Bool?
    let declined: Bool?
}
