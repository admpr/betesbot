import Foundation

enum LibreHTTP {
    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.waitsForConnectivity = false
        return config
    }

    final class Delegate: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            nil
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge
        ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
            // Keep platform TLS trust evaluation. Never negotiate another login mechanism.
            if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
                return (.performDefaultHandling, nil)
            }
            return (.cancelAuthenticationChallenge, nil)
        }
    }

    static func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let session = URLSession(configuration: configuration())
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request, delegate: Delegate())
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1_048_576 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return (data, response)
    }

    /// Check the envelope before decoding the endpoint-specific data. Errors may be
    /// HTTP 200, and an unfinished account step can include a plausible auth ticket.
    static func check(_ http: Int, data: Data, signingIn: Bool) throws {
        let envelope = try? JSONDecoder().decode(Status.self, from: data)
        let code = envelope?.status
        if http == 429 || http == 430 || code == 429 || code == 430 || envelope?.locked == true {
            throw LibreClientError.rateLimited
        }
        if http == 426 || code == 920 || envelope?.update == true {
            throw LibreClientError.updateRequired
        }
        if envelope?.action == true || (code == 4 && signingIn) {
            throw LibreClientError.consentRequired
        }
        if http == 401 || code == 401 || code == 2 {
            throw signingIn ? LibreClientError.credentials : LibreClientError.expired
        }
        if http == 403 || http == 404 || code == 403 || code == 404 || code == 4 {
            throw LibreClientError.noAccess
        }
        if http >= 500 || http == 408 { throw LibreClientError.unavailable }
        guard http == 200, code == 0, envelope?.error == false else {
            throw LibreClientError.invalidResponse
        }
    }

    private struct Status: Decodable {
        let status: Int?
        let action: Bool
        let update: Bool
        let locked: Bool
        let error: Bool

        enum Key: CodingKey {
            case status, data, error, step, challenge, minimumVersion, lockout
        }

        init(from decoder: Decoder) throws {
            let root = try decoder.container(keyedBy: Key.self)
            status = try root.decodeIfPresent(Int.self, forKey: .status)
            // Connections have an array payload. Other endpoints and failure
            // envelopes can carry account instructions in a dictionary.
            let payload = try? root.nestedContainer(keyedBy: Key.self, forKey: .data)
            func present(_ key: Key) -> Bool {
                (try? root.decodeNil(forKey: key)) == false ||
                (try? payload?.decodeNil(forKey: key)) == false
            }
            action = present(.step) || present(.challenge)
            update = present(.minimumVersion)
            locked = present(.lockout)
            error = present(.error)
        }
    }
}
