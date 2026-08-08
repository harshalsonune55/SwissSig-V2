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
    case hackathons(page: Int, pageSize: Int)
    case myProfile
    case saveProfile
    case profile(userId: String)
    case teammates(externalId: String, page: Int, pageSize: Int)
    case markReady(externalId: String)
    case unmarkReady(externalId: String)
    case readyCounts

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
        case .commentCounts:
            return "/api/comments/counts"
        case .hackathons:
            return "/api/hackathons"
        case .myProfile, .saveProfile:
            return "/api/profiles/me"
        case .profile(let userId):
            return "/api/profiles/\(userId)"
        case .teammates(let externalId, _, _), .markReady(let externalId), .unmarkReady(let externalId):
            return "/api/teammates/\(externalId)"
        case .readyCounts:
            return "/api/teammates/counts"
        }
    }

    var method: HTTPMethod {
        switch self {
        case .signup, .login, .appleSignIn, .googleSignIn, .likeArticle, .dislikeArticle,
             .addComment, .commentCounts, .saveProfile, .markReady, .readyCounts:
            return .post
        case .newsFeed, .videoFeed, .likedList, .dislikedList, .currentUser, .comments, .hackathons,
             .myProfile, .profile, .teammates:
            return .get
        case .deleteSaved, .deleteAccount, .deleteComment, .unmarkReady:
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
