import Foundation
import XCTest
@testable import BetesBot

private let endpoint = "https://demo.invalid:8443"
private let token = "demo_test-123.~"

private actor Stub {
    private var replies: [(Int, String)]
    private(set) var requests = [URLRequest]()

    init(_ replies: [(Int, String)]) {
        self.replies = replies
    }

    nonisolated func client() throws -> DemoAIClient {
        try DemoAIClient(endpoint: endpoint + "/", token: token) { try await self.send($0) }
    }

    private func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        guard !replies.isEmpty else { throw URLError(.badURL) }
        let (code, body) = replies.removeFirst()
        let url = try XCTUnwrap(request.url)
        return (Data(body.utf8), try XCTUnwrap(HTTPURLResponse(
            url: url, statusCode: code, httpVersion: nil, headerFields: nil
        )))
    }
}

final class DemoAIClientTests: XCTestCase {
    func testSnapshotRequiresDemoEvenWithAnActiveWatch() {
        var diary = DemoDiary.make()
        diary.demoDay = nil
        XCTAssertNil(DemoAISnapshot(diary: diary))
        XCTAssertNil(DemoAISnapshot(diary: Diary()))
    }

    func testDemoSnapshotIncludesOnlySummaryFieldsAndConfirmedTimes() throws {
        var diary = DemoDiary.make()
        diary.notes = "never sent"
        let snapshot = try XCTUnwrap(DemoAISnapshot(diary: diary))
        let data = try JSONEncoder().encode(snapshot)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["status", "first", "second", "pending", "mornings", "today", "yesterday"])
        XCTAssertEqual(object["today"] as? [String: Int], ["entries": 2, "readings": 73])
        XCTAssertEqual(object["yesterday"] as? [String: Int], ["entries": 2, "readings": 73])
        XCTAssertEqual(snapshot.status, "active")
        XCTAssertTrue(snapshot.pending)
        XCTAssertEqual(snapshot.mornings.map(\.day), [0, -1, -2, -3, -4, -5, -6])
        let rows = try XCTUnwrap(object["mornings"] as? [[String: Any]])
        for row in rows {
            XCTAssertEqual(Set(row.keys), ["day", "outcome", "mealTime", "workoutStart", "workoutEnd",
                                           "start", "end", "change"])
        }
        let pending = try XCTUnwrap(rows.first)
        XCTAssertEqual(pending["outcome"] as? String, Morning.Outcome.timeNeeded.rawValue)
        XCTAssertEqual(pending["workoutStart"] as? String, "08:00")
        XCTAssertEqual(pending["workoutEnd"] as? String, "09:00")
        for key in ["mealTime", "start", "end", "change"] { XCTAssertTrue(pending[key] is NSNull) }
        XCTAssertEqual(snapshot.mornings.dropFirst().first?.mealTime, "09:20")
        for excluded in [diary.notes, DemoDiary.photoID, DemoDiary.oats.name, "current-0", "One jar"] {
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(excluded))
        }
        XCTAssertEqual(try JSONDecoder().decode(DemoAISnapshot.self, from: data), snapshot)
    }

    func testSnapshotBoundsAndOrdersFrozenMornings() throws {
        var diary = DemoDiary.make()
        let day = try XCTUnwrap(diary.demoDay)
        let offsets = [-366, -365] + Array(-16...1)
        let mornings = offsets.map {
            Morning(id: String($0), time: day.shifted(days: $0), workout: nil, outcome: .timeUnknown)
        }
        diary.watch?.setStatus(.paused, report: Comparison(mornings: mornings))
        let snapshot = try XCTUnwrap(DemoAISnapshot(diary: diary))
        XCTAssertEqual(snapshot.status, "paused")
        XCTAssertEqual(snapshot.mornings.map(\.day), Array((-13...0).reversed()))
        diary.watch?.frozen = Comparison(mornings: Array(mornings.prefix(2)))
        XCTAssertEqual(DemoAISnapshot(diary: diary)?.mornings.map(\.day), [-365])
    }

    func testOriginAndTokenValidation() {
        for address in ["http://demo.invalid", "ftp://localhost", "https:///v1", endpoint + "/v1",
                        endpoint + "?token=x", endpoint + "#fragment", "https://user:pass@demo.invalid",
                        "https://demo.invalid:65536", "http://localhost.example.invalid"] {
            XCTAssertThrowsError(try DemoAIClient(endpoint: address, token: token))
        }
        for value in ["abcdefghijk", String(repeating: "a", count: 161), token + " ", token + "\r\n", token + "/"] {
            XCTAssertThrowsError(try DemoAIClient(endpoint: endpoint, token: value))
        }
        for host in ["localhost", "127.0.0.1", "[::1]"] {
            let address = "http://\(host):8080"
            #if targetEnvironment(simulator)
            XCTAssertNoThrow(try DemoAIClient(endpoint: address, token: token))
            #else
            XCTAssertThrowsError(try DemoAIClient(endpoint: address, token: token))
            #endif
        }
    }

    func testAuthenticatedDemoRequestsAndReviewLifecycle() async throws {
        let stub = Stub([
            (200, #"{"provider":"local","bot":false}"#),
            (200, #"{"provider":"local","reply":"Hello","action":"none","tools":[]}"#),
            (200, #"{"provider":"grok-bot","status":"pending"}"#),
            (200, #"{"provider":"grok-bot","status":"complete","decision":"ask"}"#),
            (204, "")
        ])
        let client = try stub.client()
        let snapshot = try XCTUnwrap(DemoAISnapshot(diary: DemoDiary.make()))
        let id = UUID()
        let provider = try await client.connect()
        let reply = try await client.chat(message: "Hi", history: [DemoAITurn(role: "user", content: "Demo")],
                                          snapshot: snapshot)
        let start = try await client.startReview(id: id, snapshot: snapshot)
        let result = try await client.review(id: id)
        try await client.cancelReview(id: id)
        XCTAssertEqual(provider.provider, "local")
        XCTAssertFalse(provider.bot)
        XCTAssertEqual(reply.reply, "Hello")
        XCTAssertEqual(start.status, "pending")
        XCTAssertEqual(result.decision, "ask")

        let requests = await stub.requests
        XCTAssertEqual(requests.map(\.httpMethod), ["GET", "POST", "POST", "GET", "DELETE"])
        let review = endpoint + "/v1/reviews/" + id.uuidString
        XCTAssertEqual(requests.map { $0.url?.absoluteString }, [
            endpoint + "/v1/status", endpoint + "/v1/chat", endpoint + "/v1/reviews", review, review
        ])
        for request in requests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer " + token)
            XCTAssertFalse(request.httpShouldHandleCookies)
            XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
            guard request.httpMethod == "POST" else {
                XCTAssertNil(request.httpBody)
                continue
            }
            let data = try XCTUnwrap(request.httpBody)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(json["mode"] as? String, "demo")
            let summary = try JSONSerialization.data(withJSONObject: XCTUnwrap(json["snapshot"]))
            XCTAssertEqual(try JSONDecoder().decode(DemoAISnapshot.self, from: summary), snapshot)
            if request.url?.lastPathComponent == "chat" {
                XCTAssertEqual(Set(json.keys), ["mode", "message", "history", "snapshot"])
                XCTAssertEqual(json["message"] as? String, "Hi")
                XCTAssertEqual(json["history"] as? [[String: String]], [["role": "user", "content": "Demo"]])
            } else {
                XCTAssertEqual(Set(json.keys), ["mode", "reviewId", "snapshot"])
                XCTAssertEqual(json["reviewId"] as? String, id.uuidString)
            }
        }
    }

    func testFailuresNeverSurfaceServerDetails() async throws {
        let valid = #"{"provider":"grok","bot":true}"#
        let stub = Stub([(503, "internal detail"), (307, valid), (200, "internal detail"),
                         (200, valid + String(repeating: " ", count: 65_536))])
        let client = try stub.client()
        for expected in [DemoAIClientError.providerUnavailable, .invalidResponse, .invalidResponse, .invalidResponse] {
            do {
                _ = try await client.connect()
                XCTFail("Expected failure")
            } catch {
                XCTAssertEqual(error as? DemoAIClientError, expected)
                XCTAssertFalse(error.localizedDescription.contains("internal detail"))
            }
        }
    }
}
