import Foundation

enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case delete = "DELETE"
}

enum APIEndpoint {
    case signup
    case login
    case appleSignIn
    case googleSignIn
    case currentUser
    case deleteAccount
    case newsFeed(page: Int, pageSize: Int, topic: String, country: String? = nil, language: String? = nil)
    case videoFeed(page: Int, pageSize: Int, country: String? = nil, language: String? = nil)
    case likeArticle
    case dislikeArticle
    case likedList(page: Int, pageSize: Int)
    case dislikedList(page: Int, pageSize: Int)
    case deleteSaved(direction: SwipeDirection, externalId: String)
    case comments(externalId: String, page: Int, pageSize: Int)
    case addComment(externalId: String)
    case deleteComment(commentId: String)
    case commentCounts
    case likeComment(commentId: String)
    case unlikeComment(commentId: String)
    case hackathons(page: Int, pageSize: Int)
    case myProfile
    case saveProfile
    /// `hackathon` decides the connection state and therefore whether contact details
    /// come back — connections are per-hackathon, so a profile has no single answer.
    case profile(userId: String, hackathon: String? = nil)
    case teammates(externalId: String, page: Int, pageSize: Int)
    case markReady(externalId: String)
    case unmarkReady(externalId: String)
    case readyCounts
    case sendConnectionRequest
    case incomingRequests(page: Int, pageSize: Int)
    case outgoingRequests(page: Int, pageSize: Int)
    case pendingRequestCount
    case acceptRequest(requestId: String)
    case declineRequest(requestId: String)
    case withdrawRequest(requestId: String)
    case connections(page: Int, pageSize: Int)
    case removeConnection(connectionId: String)
    case discussion(externalId: String, page: Int, pageSize: Int)
    case addDiscussionPost(externalId: String)
    case deleteDiscussionPost(postId: String)
    case discussionCounts
    case blockUser
    case unblockUser(userId: String)
    case blockedUsers
    case reportContent
    case notifications(page: Int, pageSize: Int)
    case markNotificationsRead
    case unreadNotificationCount

    var path: String {
        switch self {
        case .signup: return "/api/auth/signup"
        case .login: return "/api/auth/login"
        case .appleSignIn: return "/api/auth/apple"
        case .googleSignIn: return "/api/auth/google"
        case .currentUser, .deleteAccount: return "/api/auth/me"
        case .newsFeed: return "/api/news"
        case .videoFeed: return "/api/videos"
        case .likeArticle: return "/api/saved/liked"
        case .dislikeArticle: return "/api/saved/disliked"
        case .likedList: return "/api/saved/liked"
        case .dislikedList: return "/api/saved/disliked"
        case .deleteSaved(let direction, let externalId):
            let directionPath = direction == .like ? "liked" : "disliked"
            return "/api/saved/\(directionPath)/\(externalId)"
        case .comments(let externalId, _, _), .addComment(let externalId):
            return "/api/comments/\(externalId)"
        case .deleteComment(let commentId):
            return "/api/comments/id/\(commentId)"
        case .likeComment(let commentId), .unlikeComment(let commentId):
            return "/api/comments/id/\(commentId)/like"
        case .commentCounts:
            return "/api/comments/counts"
        case .hackathons:
            return "/api/hackathons"
        case .myProfile, .saveProfile:
            return "/api/profiles/me"
        case .profile(let userId, _):
            return "/api/profiles/\(userId)"
        case .teammates(let externalId, _, _), .markReady(let externalId), .unmarkReady(let externalId):
            return "/api/teammates/\(externalId)"
        case .readyCounts:
            return "/api/teammates/counts"
        case .sendConnectionRequest:
            return "/api/connections/requests"
        case .incomingRequests:
            return "/api/connections/requests/incoming"
        case .outgoingRequests:
            return "/api/connections/requests/outgoing"
        case .pendingRequestCount:
            return "/api/connections/requests/pending-count"
        case .acceptRequest(let requestId):
            return "/api/connections/requests/\(requestId)/accept"
        case .declineRequest(let requestId):
            return "/api/connections/requests/\(requestId)/decline"
        case .withdrawRequest(let requestId):
            return "/api/connections/requests/\(requestId)"
        case .connections:
            return "/api/connections/"
        case .removeConnection(let connectionId):
            return "/api/connections/\(connectionId)"
        case .discussion(let externalId, _, _), .addDiscussionPost(let externalId):
            return "/api/discussions/\(externalId)"
        case .deleteDiscussionPost(let postId):
            return "/api/discussions/id/\(postId)"
        case .discussionCounts:
            return "/api/discussions/counts"
        case .blockUser, .blockedUsers:
            return "/api/moderation/blocks"
        case .unblockUser(let userId):
            return "/api/moderation/blocks/\(userId)"
        case .reportContent:
            return "/api/moderation/reports"
        case .notifications:
            return "/api/notifications/"
        case .markNotificationsRead:
            return "/api/notifications/read"
        case .unreadNotificationCount:
            return "/api/notifications/unread-count"
        }
    }

    var method: HTTPMethod {
        switch self {
        case .signup, .login, .appleSignIn, .googleSignIn, .likeArticle, .dislikeArticle,
             .addComment, .commentCounts, .likeComment, .saveProfile, .markReady, .readyCounts,
             .sendConnectionRequest, .acceptRequest, .declineRequest,
             .addDiscussionPost, .discussionCounts,
             .blockUser, .reportContent, .markNotificationsRead:
            return .post
        case .newsFeed, .videoFeed, .likedList, .dislikedList, .currentUser, .comments, .hackathons,
             .myProfile, .profile, .teammates,
             .incomingRequests, .outgoingRequests, .pendingRequestCount, .connections, .discussion, .blockedUsers,
             .notifications, .unreadNotificationCount:
            return .get
        case .deleteSaved, .deleteAccount, .deleteComment, .unlikeComment, .unmarkReady,
             .withdrawRequest, .removeConnection, .deleteDiscussionPost, .unblockUser:
            return .delete
        }
    }

    var requiresAuth: Bool {
        switch self {
        case .signup, .login, .appleSignIn, .googleSignIn:
            return false
        default:
            return true
        }
    }

    /// A 401 from these endpoints means "those credentials are wrong", not "your session
    /// ended" — so it must not trigger the global sign-out that other endpoints do.
    var handlesUnauthorizedItself: Bool {
        switch self {
        case .signup, .login, .appleSignIn, .googleSignIn:
            return true
        default:
            return false
        }
    }

    var queryItems: [URLQueryItem]? {
        switch self {
        case .newsFeed(let page, let pageSize, let topic, let country, let language):
            var items = [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize)),
                URLQueryItem(name: "topic", value: topic),
            ]
            if let country {
                items.append(URLQueryItem(name: "country", value: country))
            }
            if let language {
                items.append(URLQueryItem(name: "language", value: language))
            }
            return items
        case .videoFeed(let page, let pageSize, let country, let language):
            var items = [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize)),
            ]
            if let country {
                items.append(URLQueryItem(name: "country", value: country))
            }
            if let language {
                items.append(URLQueryItem(name: "language", value: language))
            }
            return items
        case .hackathons(let page, let pageSize):
            return [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize)),
            ]
        case .teammates(_, let page, let pageSize):
            return [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize)),
            ]
        case .profile(_, let hackathon):
            guard let hackathon else { return nil }
            return [URLQueryItem(name: "hackathon", value: hackathon)]
        case .incomingRequests(let page, let pageSize),
             .outgoingRequests(let page, let pageSize),
             .connections(let page, let pageSize):
            return [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize)),
            ]
        case .notifications(let page, let pageSize):
            return [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize)),
            ]
        case .discussion(_, let page, let pageSize):
            return [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize)),
            ]
        case .comments(_, let page, let pageSize):
            return [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize)),
            ]
        case .likedList(let page, let pageSize), .dislikedList(let page, let pageSize):
            return [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "pageSize", value: String(pageSize)),
            ]
        default:
            return nil
        }
    }
}
