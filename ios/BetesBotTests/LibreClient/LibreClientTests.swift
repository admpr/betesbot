import Foundation
import XCTest
@testable import BetesBot

extension LibreSession {
    static func fake(expiresAt: Date = Date().addingTimeInterval(3600)) throws -> LibreSession {
        try LibreSession(region: .eu, token: "synthetic-ticket",
                         accountID: String(repeating: "a", count: 64), expiresAt: expiresAt)
    }
}

private let user = "00000000-0000-0000-0000-000000000001"
private let patient = "00000000-0000-0000-0000-000000000002"
private let login = """
{"status":0,"data":{"user":{"id":"\(user)"},"authTicket":{"token":"synthetic-ticket","expires":4102444800}}}
"""

/// No protocol registration or shared mutable state. An unexpected extra call fails the test.
private actor Stub {
    private var replies: [(Int, String)]
    private(set) var requests = [URLRequest]()

    init(_ replies: [(Int, String)]) {
        self.replies = replies
    }

    nonisolated var client: LibreClient {
        LibreClient { try await self.send($0) }
    }

    private func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        guard !replies.isEmpty else {
            XCTFail("Unexpected network request")
            throw URLError(.badURL)
        }
        let (status, body) = replies.removeFirst()
        let url = try XCTUnwrap(request.url)
        return (Data(body.utf8), try XCTUnwrap(HTTPURLResponse(
            url: url, statusCode: status, httpVersion: nil, headerFields: nil
        )))
    }
}

private func assertError<T>(
    _ expected: LibreClientError, file: StaticString = #filePath, line: UInt = #line,
    _ operation: () async throws -> T
) async {
    do {
        _ = try await operation()
        XCTFail("Expected failure", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? LibreClientError, expected, file: file, line: line)
    }
}

private func graph(_ current: String, history: String = "", patientID: String = patient) -> String {
    """
    {"status":0,"data":{"connection":{"patientId":"\(patientID)","glucoseMeasurement":\(current)},
    "graphData":[\(history)]}}
    """
}

private func reading(_ value: String, time: String = "2/29/2024 1:02:03 PM") -> String {
    """
    {"FactoryTimestamp":"\(time)","Timestamp":"12/12/2099 6:00:00 AM","isHigh":false,"isLow":false,\(value)}
    """
}

final class LibreClientTests: XCTestCase {
    func testRegionalLoginConnectionsAndGraphKeepCredentialsSeparate() async throws {
        let stub = Stub([
            (200, #"{"status":0,"data":{"redirect":true,"region":"EU2"}}"#),
            (200, login),
            (200, """
            {"status":0,"data":[{"id":"other","patientId":"\(patient)","firstName":" Test ","lastName":"Profile"}]}
            """),
            (200, graph("null"))
        ])
        let client = stub.client
        let session = try await client.signIn(email: "test@example.invalid", password: "dummy")
        XCTAssertEqual(session.expiresAt, Date(timeIntervalSince1970: 4_102_444_800))
        let encoded = try JSONEncoder().encode(session)
        let stored = String(decoding: encoded, as: UTF8.self)
        for excluded in ["dummy", "test@example.invalid", user, "password", "libreview.io"] {
            XCTAssertFalse(stored.contains(excluded))
        }
        let restored = try JSONDecoder().decode(LibreSession.self, from: encoded)
        XCTAssertEqual(restored, session)
        let people = try await client.connections(session: restored)
        XCTAssertEqual(people, [LibreConnection(id: patient, name: "Test Profile")])
        let snapshot = try await client.glucose(session: restored, patientID: patient)
        XCTAssertEqual(snapshot, LibreSnapshot(latest: nil, history: []))

        let requests = await stub.requests
        XCTAssertEqual(requests.map(\.httpMethod), ["POST", "POST", "GET", "GET"])
        XCTAssertEqual(requests.map { $0.url?.absoluteString }, [
            "https://api-eu.libreview.io/llu/auth/login",
            "https://api-eu2.libreview.io/llu/auth/login",
            "https://api-eu2.libreview.io/llu/connections",
            "https://api-eu2.libreview.io/llu/connections/\(patient)/graph"
        ])
        for request in requests {
            XCTAssertFalse(request.httpShouldHandleCookies)
            XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
            XCTAssertEqual(request.value(forHTTPHeaderField: "product"), "llu.ios")
            XCTAssertEqual(request.value(forHTTPHeaderField: "version"), "4.16.0")
            if request.httpMethod == "POST" {
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                XCTAssertNil(request.value(forHTTPHeaderField: "Account-Id"))
                let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
                XCTAssertEqual(body, ["email": "test@example.invalid", "password": "dummy"])
            } else {
                XCTAssertNil(request.httpBody)
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer synthetic-ticket")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Account-Id"),
                               "7ac1b8d7010bb6cd3a3e84e7f90136b880bbc899e428ece49333372911ab9052")
            }
        }
    }

    func testPrivateSessionAndHTTPRedirectRefusal() async throws {
        let config = LibreHTTP.configuration()
        XCTAssertNil(config.urlCache)
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertNil(config.urlCredentialStorage)
        XCTAssertLessThanOrEqual(config.timeoutIntervalForResource, 30)
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let url = try XCTUnwrap(URL(string: "https://example.invalid"))
        let redirect = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 307, httpVersion: nil, headerFields: nil))
        let next = URLRequest(url: try XCTUnwrap(URL(string: "https://elsewhere.invalid")))
        // The task is never resumed. Exercise the delegate directly.
        let result = await LibreHTTP.Delegate().urlSession(
            session, task: session.dataTask(with: url), willPerformHTTPRedirection: redirect, newRequest: next
        )
        XCTAssertNil(result)
        let client = LibreClient { _ in (Data(login.utf8), redirect) }
        await assertError(.invalidResponse) { try await client.signIn(email: "test", password: "dummy") }
    }

    func testRejectsUntrustedOrRepeatedRegionBeforeResendingPassword() async {
        for code in ["eu", "cn", "us", "eu.example.invalid", "de@elsewhere.invalid", "eu2/foo"] {
            let client = Stub([(200, #"{"status":0,"data":{"redirect":true,"region":"\#(code)"}}"#)]).client
            await assertError(.noAccess) { try await client.signIn(email: "test", password: "dummy") }
        }
        let loop = Stub([
            (200, #"{"status":0,"data":{"redirect":true,"region":"de"}}"#),
            (200, #"{"status":0,"data":{"redirect":true,"region":"eu"}}"#)
        ])
        await assertError(.invalidResponse) { try await loop.client.signIn(email: "test", password: "dummy") }
    }

    func testSignInRejectsAccountStepsLockoutsAndUnsupportedResponsesWithoutRetry() async {
        let cases: [(Int, String, LibreClientError)] = [
            (401, "", .credentials),
            (400, #"{"status":2}"#, .credentials),
            (200, #"{"status":2,"error":{"message":"do not surface"}} "#, .credentials),
            (200, #"{"status":4,"data":{"step":{"type":"tou"}}}"#, .consentRequired),
            (200, login.replacingOccurrences(of: #""user":"#, with: #""step":{"type":"verifyEmail"},"user":"#), .consentRequired),
            (200, #"{"status":0,"data":{"challenge":true}}"#, .consentRequired),
            (403, #"{"status":920,"data":{"minimumVersion":"99.0"}}"#, .updateRequired),
            (429, "", .rateLimited),
            (430, #"{"code":60,"data":{"lockout":300}}"#, .rateLimited),
            (200, #"{"status":429,"data":{"data":{"lockout":120}}}"#, .rateLimited),
            (503, "", .unavailable),
            (307, login, .invalidResponse),
            (200, login.replacingOccurrences(of: "4102444800", with: "100"), .expired),
            (200, login.replacingOccurrences(of: "4102444800", with: "4102444800000"), .invalidResponse),
            (200, login.replacingOccurrences(of: #""status":0,"#, with: ""), .invalidResponse),
            (200, login.replacingOccurrences(of: #""status":0"#, with: #""status":999"#), .invalidResponse),
            (200, "<html>", .invalidResponse)
        ]
        for (status, body, expected) in cases {
            let client = Stub([(status, body)]).client
            await assertError(expected) { try await client.signIn(email: "test", password: "dummy") }
        }
    }

    func testRestoredSessionRejectsHeaderInjectionAndInvalidRegion() throws {
        let data = try JSONEncoder().encode(LibreSession.fake())
        let valid = String(decoding: data, as: UTF8.self)
        for (key, bad) in [("synthetic-ticket", #"bad\r\nInjected: 1"#), ("eu", "elsewhere.invalid"),
                           (String(repeating: "a", count: 64), "short")] {
            let changed = valid.replacingOccurrences(of: key, with: bad)
            XCTAssertThrowsError(try JSONDecoder().decode(LibreSession.self, from: Data(changed.utf8)))
        }
    }

    func testExpiredSessionAndUnsafePathDoNotReachTransport() async throws {
        let client = Stub([]).client
        let expired = try LibreSession.fake(expiresAt: .init(timeIntervalSince1970: 100))
        await assertError(.expired) { try await client.connections(session: expired) }
        await assertError(.noAccess) { try await client.glucose(session: .fake(), patientID: "../auth/login") }
        await assertError(.noAccess) { try await client.glucose(session: .fake(), patientID: patient + "\0/other") }
    }

    func testConnectionsRequireDistinctIdentifiersAndDisplayNames() async throws {
        let empty = Stub([(200, #"{"status":0,"data":[]}"#)])
        let connections = try await empty.client.connections(session: .fake())
        XCTAssertTrue(connections.isEmpty)
        let row = #"{"patientId":"\#(patient)","firstName":"Example"}"#
        let blank = #"{"patientId":"\#(patient)","firstName":" "}"#
        for rows in [blank, row + "," + row] {
            let client = Stub([(200, #"{"status":0,"data":[\#(rows)]}"#)]).client
            await assertError(.invalidResponse) { try await client.connections(session: .fake()) }
        }
    }

    func testReadErrorsDoNotTriggerReauthentication() async throws {
        let session = try LibreSession.fake()
        let offline = LibreClient { _ in throw URLError(.notConnectedToInternet) }
        await assertError(.offline) { try await offline.connections(session: session) }
        let timeout = LibreClient { _ in throw URLError(.timedOut) }
        await assertError(.unavailable) { try await timeout.connections(session: session) }
        let cases: [(Int, String, LibreClientError)] = [
            (401, "", .expired), (403, "", .noAccess), (200, #"{"status":4}"#, .noAccess),
            (200, #"{"status":429}"#, .rateLimited), (403, #"{"status":920}"#, .updateRequired),
            (200, #"{"status":0,"data":[{"id":"no-patient"}]}"#, .invalidResponse)
        ]
        for (status, body, expected) in cases {
            let client = Stub([(status, body)]).client
            await assertError(expected) { try await client.connections(session: session) }
        }
    }
}

final class LibreGraphTests: XCTestCase {
    private func snapshot(_ body: String) async throws -> LibreSnapshot {
        try await Stub([(200, body)]).client.glucose(session: .fake(), patientID: patient)
    }

    func testUsesFactoryUTCAndExplicitUnitsWithNoDeviceClockAdjustment() async throws {
        let latest = reading(#""ValueInMgPerDl":119,"Value":6.6,"GlucoseUnits":0,"TrendArrow":4"#)
        let history = [
            reading(#""Value":90,"GlucoseUnits":1,"TrendArrow":0"#, time: "02/29/2024 12:00:00 AM"),
            reading(#""Value":5.3,"GlucoseUnits":0"#, time: "2/29/2024 12:00:00 PM"),
            reading(#""ValueInMgPerDl":144,"TrendArrow":6"#, time: "2024-02-29T12:04:00.250Z")
        ]
        let result = try await snapshot(graph(latest, history: history.joined(separator: ",")))
        let current = try XCTUnwrap(result.latest)
        XCTAssertEqual(current.time, try Date("2024-02-29T13:02:03Z", strategy: .iso8601))
        XCTAssertEqual(current.mmol, 119.0 / 18, accuracy: 1e-10)
        XCTAssertEqual(current.trend, 4)
        XCTAssertEqual(result.history.map(\.mmol), [5, 5.3, 8])
        XCTAssertEqual(result.history.map(\.trend), [nil, nil, nil])
        XCTAssertEqual(result.history.map(\.time), try [
            Date("2024-02-29T00:00:00Z", strategy: .iso8601),
            Date("2024-02-29T12:00:00Z", strategy: .iso8601),
            Date("2024-02-29T12:04:00Z", strategy: .iso8601).addingTimeInterval(0.25)
        ])
    }

    func testFactoryTimeRejectsImpossibleDatesAndTrailingData() async {
        for stamp in ["2/29/2023 1:00:00 PM", "1/1/2025 13:15:00 PM", "1/1/2025 00:01:00 AM",
                      "4/31/2025 12:00:00 AM", "12/31/2025 1:60:00 AM", "12/31/2025 1:00:00 PM UTC",
                      "2024-02-30T00:00:00Z", "2024-03-01T10:00:00Zextra", ""] {
            let item = reading(#""ValueInMgPerDl":90"#, time: stamp)
            await assertError(.invalidResponse) { try await self.snapshot(graph(item)) }
        }
        let localOnly = reading(#""ValueInMgPerDl":90"#).replacingOccurrences(of: "FactoryTimestamp", with: "Other")
        await assertError(.invalidResponse) { try await self.snapshot(graph(localOnly)) }
    }

    func testNoGraphPromotionAndNoFallbackForFlaggedCurrentValue() async throws {
        let normal = reading(#""ValueInMgPerDl":108"#)
        let high = reading(#""ValueInMgPerDl":500"#).replacingOccurrences(of: "High\":false", with: "High\":true")
        let low = reading(#""ValueInMgPerDl":40"#).replacingOccurrences(of: "Low\":false", with: "Low\":true")
        let history = [low, normal, high].joined(separator: ",")
        for value in ["null", high, low] {
            let result = try await snapshot(graph(value, history: history))
            XCTAssertNil(result.latest)
            XCTAssertEqual(result.history.map(\.mmol), [6])
        }
        let both = graph(high).replacingOccurrences(of: #""glucoseMeasurement":"#,
                                                     with: #""glucoseItem":\#(normal),"glucoseMeasurement":"#)
        let flagged = try await snapshot(both)
        XCTAssertNil(flagged.latest)
        let alternate = try await snapshot(graph(normal).replacingOccurrences(of: "glucoseMeasurement", with: "glucoseItem"))
        XCTAssertEqual(alternate.latest?.mmol, 6)
    }

    func testRejectsWrongPatientAndMalformedGraph() async {
        await assertError(.noAccess) { try await self.snapshot(graph("null", patientID: user)) }
        for body in [#"{"status":0,"data":{}}"#, graph("null").replacingOccurrences(of: "graphData", with: "unknown"),
                     graph("null").replacingOccurrences(of: "patientId", with: "id")] {
            await assertError(.invalidResponse) { try await self.snapshot(body) }
        }
    }

    func testRejectsUnknownUnitsOutOfRangeValuesAndMissingSafetyFlags() async {
        for item in [#""Value":6"#, #""Value":6,"GlucoseUnits":2"#, #""Value":100,"GlucoseUnits":0"#,
                     #""Value":6,"GlucoseUnits":1"#, #""ValueInMgPerDl":39"#, #""ValueInMgPerDl":501"#,
                     #""ValueInMgPerDl":0,"Value":6,"GlucoseUnits":0"#, #""ValueInMgPerDl":"HI""#] {
            await assertError(.invalidResponse) { try await self.snapshot(graph(reading(item))) }
        }
        let unknown = reading(#""ValueInMgPerDl":90"#).replacingOccurrences(of: "isHigh", with: "unknown")
        await assertError(.invalidResponse) { try await self.snapshot(graph(unknown)) }
    }
}
