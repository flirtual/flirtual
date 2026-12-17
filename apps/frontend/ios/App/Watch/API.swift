import Foundation

enum Mode: String, Codable, CaseIterable, Sendable {
    case love
    case friend
}

struct Issue: Error, Decodable, Sendable {
    struct Details: Sendable {
        var resetAt: Date?
    }

    private struct Entry: Decodable {
        let code: String
    }

    let error: String
    var details: Details?
    var status = 0

    private enum CodingKeys: String, CodingKey {
        case errors
    }

    init(error: String, status: Int) {
        self.error = error
        self.details = nil
        self.status = status
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let first = try container.decode([Entry].self, forKey: .errors).first else {
            throw DecodingError.dataCorruptedError(forKey: .errors, in: container, debugDescription: "No errors")
        }
        error = first.code
        details = nil
    }
}

struct SessionResponse: Decodable, Sendable {
    let user: User
}

struct User: Decodable, Identifiable, Sendable {
    struct Preferences: Decodable, Sendable {
        let language: String?
        let nsfw: Bool?
    }

    struct Connection: Decodable, Sendable {
        let type: String
        let displayName: String?
    }

    let id: String
    let age: Int?
    let activeAt: Date?
    let premium: Bool?
    let preferences: Preferences?
    let connections: [Connection]?
    let profile: Profile

    var name: String { profile.displayName ?? "" }

    func connection(_ type: String) -> Connection? {
        connections?.first { $0.type == type }
    }
}

struct Profile: Decodable, Sendable {
    struct Prompt: Decodable, Sendable {
        let prompt: String
        let response: String
    }

    let displayName: String?
    let biography: String?
    let images: [ProfileImage]
    let genders: [String]
    let sexualities: [String]
    let interests: [String]
    let games: [String]
    let platforms: [String]
    let kinks: [String]
    let customInterests: [String]
    let prompts: [Prompt]
    let relationships: [String]
    let languages: [String]
    let monopoly: String?
    let domsub: String?
    let country: String?
    let discord: String?
    let vrchat: String?
    let vrchatName: String?
    let openness: Int?
    let conscientiousness: Int?
    let agreeableness: Int?

    private enum CodingKeys: String, CodingKey {
        case displayName, biography, images, customInterests, prompts, languages
        case genders, sexualities, interests, games, platforms, kinks
        case monopoly, domsub, country, discord, vrchat, vrchatName, openness, conscientiousness, agreeableness
        case relationships = "relationshipTypes"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
        biography = try container.decodeIfPresent(String.self, forKey: .biography)
        images = try container.decodeIfPresent([ProfileImage].self, forKey: .images) ?? []
        genders = (try? container.decodeIfPresent([String].self, forKey: .genders)) ?? []
        sexualities = (try? container.decodeIfPresent([String].self, forKey: .sexualities)) ?? []
        interests = (try? container.decodeIfPresent([String].self, forKey: .interests)) ?? []
        games = (try? container.decodeIfPresent([String].self, forKey: .games)) ?? []
        platforms = (try? container.decodeIfPresent([String].self, forKey: .platforms)) ?? []
        kinks = (try? container.decodeIfPresent([String].self, forKey: .kinks)) ?? []
        customInterests = try container.decodeIfPresent([String].self, forKey: .customInterests) ?? []
        prompts = try container.decodeIfPresent([Prompt].self, forKey: .prompts) ?? []
        relationships = try container.decodeIfPresent([String].self, forKey: .relationships) ?? []
        languages = try container.decodeIfPresent([String].self, forKey: .languages) ?? []
        monopoly = try container.decodeIfPresent(String.self, forKey: .monopoly)
        domsub = try container.decodeIfPresent(String.self, forKey: .domsub)
        country = try container.decodeIfPresent(String.self, forKey: .country)
        discord = try? container.decodeIfPresent(String.self, forKey: .discord)
        vrchat = try? container.decodeIfPresent(String.self, forKey: .vrchat)
        vrchatName = try? container.decodeIfPresent(String.self, forKey: .vrchatName)
        openness = try? container.decodeIfPresent(Int.self, forKey: .openness)
        conscientiousness = try? container.decodeIfPresent(Int.self, forKey: .conscientiousness)
        agreeableness = try? container.decodeIfPresent(Int.self, forKey: .agreeableness)
    }

    func tags(_ file: String) -> [String] {
        switch file {
        case "genders": genders
        case "sexualities": sexualities
        case "interests": interests
        case "games": games
        case "platforms": platforms
        case "kinks": kinks
        default: []
        }
    }
}

struct Relationship: Decodable, Sendable {
    let matched: Bool?
    let likedMe: Mode?
    let timeDiff: Int?
    let distance: String?
}

struct ProfileImage: Decodable, Identifiable, Sendable {
    let id: String
}

struct DataEntry: Decodable, Identifiable, Sendable {
    let id: String
    var name: String?
}

struct QueueLimits: Decodable, Sendable {
    struct Usage: Decodable, Sendable {
        let used: Int
        let max: Int
    }

    let likes: Usage
    let browses: Usage
    let resetAt: Date?
}

struct Queue: Decodable, Sendable {
    let previous: String?
    let next: [String]
    let limits: QueueLimits?
    let pending: Bool
}

struct Response: Decodable, Sendable {
    let match: Bool
    let matchKind: Mode?
    let conversationId: String?
}

struct Message: Decodable, Identifiable, Sendable {
    let id: String
    let content: String?
    let senderId: String?
    let system: Bool
    let createdAt: Date

    private enum CodingKeys: String, CodingKey {
        case id, senderId, system, createdAt
        case content = "maskedText"
    }
}

struct Conversation: Decodable, Identifiable, Sendable {
    let id: String
    let kind: Mode
    let lastMessage: Message?
    let unread: Bool
    let userId: String?
    let createdAt: Date
}

struct Like: Decodable, Identifiable, Sendable {
    let profileId: String
    let kind: Mode

    var id: String { profileId }
}

struct LikeList: Decodable, Sendable {
    let results: [Like]
    let hasMore: Bool
}

struct ConversationList: Decodable, Sendable {
    let results: [Conversation]
    let next: String?
}

struct MessageList: Decodable, Sendable {
    let messages: [Message]
    let next: String?
}

private struct Empty: Decodable {}

struct API: Sendable {
    let baseURL: URL

    private static let userInclude = "profile,profile.images,profile.prompts,connections"
    private static let sessionInclude = "user,user.profile,user.preferences"

    private var restURL: URL { URL(string: "/v2/", relativeTo: baseURL)!.absoluteURL }

    func session() async throws -> SessionResponse {
        try await request("session", query: ["include": Self.sessionInclude])
    }

    func queue(_ mode: Mode) async throws -> Queue {
        try await request("matchmaking/queues/\(mode.rawValue)")
    }

    func respond(_ type: String, to userId: String, mode: Mode, source: String? = nil) async throws -> Response {
        do {
            return try await request("matchmaking/queues/\(mode.rawValue)/responses", method: "POST", body: [
                "type": type,
                "target_id": userId,
                "source": source ?? mode.rawValue
            ])
        } catch var issue as Issue where issue.error == "out_of_likes" || issue.error == "out_of_browses" {
            // The refusal doesn't say when the limits reset; the queue does.
            issue.details = Issue.Details(resetAt: try? await queue(mode).limits?.resetAt)
            throw issue
        }
    }

    func unmatch(_ userId: String) async throws {
        let _: Empty = try await request("relationships/\(userId)/match", method: "DELETE")
    }

    func likes(offset: Int = 0) async throws -> LikeList {
        try await request("relationships/likes", query: ["offset": String(offset)])
    }

    func user(_ id: String) async throws -> User {
        try await request("users/\(id)", query: ["include": Self.userInclude])
    }

    func relationship(_ userId: String) async throws -> Relationship {
        try await request("relationships/\(userId)")
    }

    func entries(_ file: String, locale: String? = nil) async throws -> [DataEntry] {
        try await request("catalog/\(file)", query: locale.map { ["locale": $0] } ?? [:])
    }

    func conversations(cursor: String? = nil) async throws -> ConversationList {
        try await request("conversations", query: cursor.map { ["cursor": $0] } ?? [:])
    }

    func messages(_ conversationId: String) async throws -> MessageList {
        try await request("conversations/\(conversationId)/messages")
    }

    func send(_ text: String, to conversationId: String, clientId: String = UUID().uuidString.lowercased()) async throws {
        let _: Empty = try await request("conversations/\(conversationId)/messages", method: "POST", body: ["text": text, "client_id": clientId])
    }

    func markRead(_ conversationId: String) async throws {
        let _: Empty = try await request("conversations/\(conversationId)/read", method: "PUT")
    }

    func report(_ userId: String, reason: String, message: String) async throws {
        let _: Empty = try await request("moderation/reports", method: "POST", body: ["target_id": userId, "reason_id": reason, "message": message])
    }

    func block(_ userId: String) async throws {
        let _: Empty = try await request("relationships/\(userId)/block", method: "POST")
    }

    func imageURL(_ image: ProfileImage, variant: String = "profile") -> URL {
        var components = URLComponents(url: URL(string: "/v1/images/\(image.id)/view", relativeTo: baseURL)!.absoluteURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "type", value: variant)]
        return components.url!
    }

    // The watch's network path takes a moment to come up after launch, and often drops while
    // switching between the phone's Bluetooth proxy and Wi-Fi.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForResource = 60
        return URLSession(configuration: configuration)
    }()

    static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: value) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: value) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: value))
        }
        return decoder
    }()

    private func request<T: Decodable>(
        _ path: String,
        method: String = "GET",
        query: [String: String] = [:],
        body: [String: String]? = nil
    ) async throws -> T {
        var components = URLComponents(url: restURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }

        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if method != "GET" {
            request.setValue(UUID().uuidString.lowercased(), forHTTPHeaderField: "Idempotency-Key")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }

        let (data, response) = try await data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        guard (200..<300).contains(status) else {
            var issue = (try? Self.decoder.decode(Issue.self, from: data)) ?? Issue(error: "unknown", status: status)
            issue.status = status
            throw issue
        }

        if T.self == Empty.self { return Empty() as! T }
        return try Self.decoder.decode(T.self, from: data)
    }

    private func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        var attempt = 0
        while true {
            do {
                return try await Self.session.data(for: request)
            } catch let error as URLError where request.httpMethod == "GET" && error.code != .cancelled && attempt < 2 {
                attempt += 1
                try await Task.sleep(for: .seconds(attempt))
            }
        }
    }
}
