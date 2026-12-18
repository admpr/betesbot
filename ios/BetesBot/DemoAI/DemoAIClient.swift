import Foundation

struct DemoAITurn: Codable, Sendable {
    let role: String
    let content: String
}

struct DemoAIReply: Codable, Sendable {
    let reply: String
    let action: String
    let provider: String
    let tools: [String]
}

struct DemoAIReview: Codable, Sendable {
    let status: String
    let decision: String?
    let provider: String
}

/// Separate from DemoAISnapshot so a chat request can never include this field.
struct SharedLibreReading: Encodable, Sendable {
    let source = "LibreLinkUp"
    let mmolL: Double
    let measuredAt: Int
    let trend: String?

    @MainActor init?(feed: LibreFeed, now: Date) {
        guard let latest = feed.previewTrace.last, feed.isFresh(latest, at: now),
              Calendar.current.isDate(latest.time, inSameDayAs: now) else { return nil }
        mmolL = latest.mmol
        measuredAt = Int(latest.time.timeIntervalSince1970)
        trend = feed.current?.trend.flatMap(LibreTrend.init)?.description
    }
}

enum DemoAIClientError: LocalizedError, Equatable, Sendable {
    case invalidConfiguration, rejected, providerUnavailable, unavailable, invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration: "Check the demo server address and session token."
        case .rejected: "The demo server rejected the session."
        case .providerUnavailable: "The demo provider is temporarily unavailable."
        case .unavailable: "Couldn’t reach the demo server."
        case .invalidResponse: "The demo server returned an unexpected response."
        }
    }
}

struct DemoAIClient: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private let origin: URL
    private let token: String
    private let transport: Transport

    init(endpoint: String, token: String) throws {
        // Reuse the ephemeral, redirect-denying transport and its 1 MiB streaming cap.
        try self.init(endpoint: endpoint, token: token) { try await LibreHTTP.send($0) }
    }

    init(endpoint: String, token: String, transport: @escaping Transport) throws {
        guard (12...160).contains(token.utf8.count),
              token.utf8.allSatisfy({ $0 < 128 }),
              token.wholeMatch(of: #/[a-zA-Z0-9._~-]+/#) != nil,
              let parts = URLComponents(string: endpoint, encodingInvalidCharacters: false),
              let host = parts.host?.lowercased(), !host.isEmpty, !endpoint.contains("%"),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              !endpoint.hasSuffix(":"), !endpoint.hasSuffix(":/"),
              (1...65535).contains(parts.port ?? 443),
              let url = parts.url else { throw DemoAIClientError.invalidConfiguration }
        let scheme = parts.scheme?.lowercased()
        var allowed = scheme == "https"
        #if targetEnvironment(simulator)
        if scheme == "http" && ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host) {
            allowed = true
        }
        #endif
        guard allowed else { throw DemoAIClientError.invalidConfiguration }
        self.origin = url
        self.token = token
        self.transport = transport
    }

    struct Status: Decodable, Sendable {
        let provider: String
        let bot: Bool
    }

    private struct Chat: Encodable {
        let mode = "demo"
        let message: String
        let history: [DemoAITurn]
        let snapshot: DemoAISnapshot
    }

    private struct Review: Encodable {
        let mode = "demo"
        let reviewId: UUID
        let snapshot: DemoAISnapshot
        let liveGlucose: SharedLibreReading?
        let manual: Bool?
    }

    func connect() async throws -> Status {
        let status: Status = try await json("GET", "v1/status")
        guard ["grok", "openai", "local"].contains(status.provider) else { throw DemoAIClientError.invalidResponse }
        return status
    }

    func chat(message: String, history: [DemoAITurn], snapshot: DemoAISnapshot) async throws -> DemoAIReply {
        try await json("POST", "v1/chat", body: Chat(message: message, history: history, snapshot: snapshot))
    }

    func startReview(id: UUID, snapshot: DemoAISnapshot, liveGlucose: SharedLibreReading? = nil,
                     manual: Bool = false) async throws -> DemoAIReview {
        try await json("POST", "v1/reviews", body: Review(reviewId: id, snapshot: snapshot,
                                                          liveGlucose: liveGlucose, manual: manual ? true : nil))
    }

    func review(id: UUID) async throws -> DemoAIReview {
        try await json("GET", "v1/reviews/\(id.uuidString)")
    }

    func cancelReview(id: UUID) async throws {
        _ = try await send("DELETE", "v1/reviews/\(id.uuidString)")
    }

    private func json<Result: Decodable>(_ method: String, _ path: String,
                                          body: (any Encodable)? = nil) async throws -> Result {
        let data = try await send(method, path, body: body)
        do {
            return try JSONDecoder().decode(Result.self, from: data)
        } catch {
            throw DemoAIClientError.invalidResponse
        }
    }

    private func send(_ method: String, _ path: String, body: (any Encodable)? = nil) async throws -> Data {
        let url = origin.appending(path: path)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            guard let data = try? JSONEncoder().encode(body) else { throw DemoAIClientError.invalidConfiguration }
            request.httpBody = data
        }

        let data: Data
        let response: URLResponse
        do {
            try Task.checkCancellation()
            (data, response) = try await transport(request)
            try Task.checkCancellation()
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            throw DemoAIClientError.unavailable
        }
        guard let http = response as? HTTPURLResponse, http.url == url else {
            throw DemoAIClientError.invalidResponse
        }
        switch http.statusCode {
        case 401, 403: throw DemoAIClientError.rejected
        case 503: throw DemoAIClientError.providerUnavailable
        case 500...599: throw DemoAIClientError.unavailable
        case 200...299:
            guard data.count <= 65_536, method != "DELETE" || http.statusCode == 204 else {
                throw DemoAIClientError.invalidResponse
            }
            return data
        default: throw DemoAIClientError.invalidResponse
        }
    }
}
