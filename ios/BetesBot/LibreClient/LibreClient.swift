import CryptoKit
import Foundation

enum LibreClientError: Error, Equatable, Sendable {
    case credentials, expired, consentRequired, rateLimited, offline, unavailable
    case invalidResponse, noAccess, updateRequired
}

struct LibreConnection: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
}

struct LibreSnapshot: Equatable, Sendable {
    let latest: LibreSample?
    let history: [LibreSample]
}

struct LibreSample: Equatable, Sendable {
    let time: Date
    let mmol: Double
    let trend: Int?
}

extension UUID {
    init?(libreID: String) {
        // UUID(uuidString:) can accept an arbitrary suffix after a NUL byte.
        guard libreID.utf8.count == 36 else { return nil }
        self.init(uuidString: libreID)
    }
}

// Only a region code ever crosses the session persistence boundary. Neither the login
// response nor a restored session can supply a URL, port, or arbitrary host.
enum LibreRegion: String, Codable, Sendable {
    case eu, eu2, de, fr

    var host: String {
        switch self {
        case .eu: "api-eu.libreview.io"
        case .eu2: "api-eu2.libreview.io"
        case .de: "api-de.libreview.io"
        case .fr: "api-fr.libreview.io"
        }
    }
}

struct LibreSession: Codable, Equatable, Sendable {
    let expiresAt: Date
    fileprivate let region: LibreRegion
    fileprivate let token: String
    fileprivate let accountID: String

    init(region: LibreRegion, token: String, accountID: String, expiresAt: Date) throws {
        guard token.utf8.count <= 8192,
              token.wholeMatch(of: #/[a-zA-Z0-9._~+/-]+=*/#) != nil,
              accountID.wholeMatch(of: #/[0-9a-f]{64}/#) != nil,
              (0..<253_402_300_800).contains(expiresAt.timeIntervalSince1970)
        else { throw LibreClientError.invalidResponse }
        self.region = region
        self.token = token
        self.accountID = accountID
        self.expiresAt = expiresAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            region: values.decode(LibreRegion.self, forKey: .region),
            token: values.decode(String.self, forKey: .token),
            accountID: values.decode(String.self, forKey: .accountID),
            expiresAt: values.decode(Date.self, forKey: .expiresAt)
        )
    }
}

/// Experimental LibreLinkUp v4 follower. All account actions belong in the official app.
struct LibreClient: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private let transport: Transport

    init() {
        self.init { try await LibreHTTP.send($0) }
    }

    init(transport: @escaping Transport) {
        self.transport = transport
    }

    func signIn(email: String, password: String) async throws -> LibreSession {
        guard !email.isEmpty, !password.isEmpty else { throw LibreClientError.credentials }
        let body = try JSONEncoder().encode(["email": email, "password": password])
        var region = LibreRegion.eu
        var login: Login = try await request(region, "/llu/auth/login", body: body)
        // The API can select a region in a successful JSON response. Allow one
        // handoff only, before a ticket has been issued. HTTP redirects are refused.
        if login.redirect == true {
            guard login.authTicket == nil, let code = login.region,
                  let next = LibreRegion(rawValue: code.lowercased()), next != region
            else { throw LibreClientError.noAccess }
            region = next
            login = try await request(region, "/llu/auth/login", body: body)
        }
        guard login.redirect != true, let ticket = login.authTicket,
              let id = login.user?.id, UUID(libreID: id) != nil
        else { throw LibreClientError.invalidResponse }
        let hash = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        let session = try LibreSession(
            region: region, token: ticket.token, accountID: hash,
            expiresAt: Date(timeIntervalSince1970: TimeInterval(ticket.expires))
        )
        guard session.expiresAt > Date() else { throw LibreClientError.expired }
        return session
    }

    func connections(session: LibreSession) async throws -> [LibreConnection] {
        let rows: [Connection] = try await request(session.region, "/llu/connections", session: session)
        var seen = Set<UUID>()
        return try rows.map { row in
            guard let id = UUID(libreID: row.patientId), seen.insert(id).inserted else {
                throw LibreClientError.invalidResponse
            }
            let name = [row.firstName, row.lastName].compactMap { $0 }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }.joined(separator: " ")
            guard !name.isEmpty else { throw LibreClientError.invalidResponse }
            return LibreConnection(id: row.patientId, name: name)
        }
    }

    func glucose(session: LibreSession, patientID: String) async throws -> LibreSnapshot {
        guard let id = UUID(libreID: patientID) else { throw LibreClientError.noAccess }
        let graph: LibreGraph = try await request(
            session.region, "/llu/connections/\(patientID)/graph", session: session
        )
        return try graph.snapshot(for: id)
    }

    private func request<Payload: Decodable>(
        _ region: LibreRegion, _ path: String, body: Data? = nil, session: LibreSession? = nil
    ) async throws -> Payload {
        guard let url = URL(string: "https://\(region.host)\(path)") else {
            throw LibreClientError.invalidResponse
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-store, no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("llu.ios", forHTTPHeaderField: "product")
        request.setValue("4.16.0", forHTTPHeaderField: "version")
        if let session {
            guard session.expiresAt > Date() else { throw LibreClientError.expired }
            request.setValue("Bearer \(session.token)", forHTTPHeaderField: "Authorization")
            request.setValue(session.accountID, forHTTPHeaderField: "Account-Id")
        }
        try Task.checkCancellation()
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await transport(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .dataLengthExceedsMaximum: throw LibreClientError.invalidResponse
            case .userAuthenticationRequired, .userCancelledAuthentication: throw LibreClientError.noAccess
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                throw LibreClientError.offline
            default: throw LibreClientError.unavailable
            }
        } catch {
            throw LibreClientError.unavailable
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url == url else {
            throw LibreClientError.invalidResponse
        }
        try LibreHTTP.check(http.statusCode, data: data, signingIn: session == nil)
        guard let result = try? JSONDecoder().decode(Response<Payload>.self, from: data) else {
            throw LibreClientError.invalidResponse
        }
        return result.data
    }

    private struct Response<Payload: Decodable>: Decodable {
        let data: Payload
    }

    private struct Login: Decodable {
        struct User: Decodable { let id: String }
        struct Ticket: Decodable {
            let token: String
            let expires: Int
        }
        let user: User?
        let authTicket: Ticket?
        let redirect: Bool?
        let region: String?
    }

    private struct Connection: Decodable {
        let patientId: String
        let firstName: String?
        let lastName: String?
    }
}
