import XCTest
@testable import BetesBot

@MainActor
final class DemoAgentTests: XCTestCase {
    func testDemoChatKeepsLocalHistoryAndConfirmationPrivate() async throws {
        let model = AppModel(volatile: true)
        await model.askAssistant("Show yesterday’s breakfast")
        let client = try DemoAIClient(endpoint: "https://demo.invalid", token: "synthetic-only") { request in
            let data = try XCTUnwrap(request.httpBody)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(json["mode"] as? String, "demo")
            XCTAssertEqual(json["message"] as? String, "What happened at breakfast today?")
            XCTAssertEqual((json["history"] as? [Any])?.count, 0)
            let body = #"{"provider":"openai","reply":"When did you eat?","action":"breakfastToday","tools":["read_demo_diary"]}"#
            return (Data(body.utf8), try XCTUnwrap(HTTPURLResponse(
                url: try XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil
            )))
        }
        let start = model.diary
        model.demoAI.connect(client, host: "demo.invalid", diary: model.diary, status: .init(provider: "openai", bot: false))
        await model.askAssistant("What happened at breakfast today?")
        XCTAssertEqual(model.conversation.last?.providerName, "OpenAI")
        XCTAssertEqual(model.conversation.last?.response.link, "Check meal time")
        await model.askAssistant("I ate 15 minutes before training")
        XCTAssertNil(model.conversation.last?.providerName)
        XCTAssertEqual(model.diary, start)
        await model.askAssistant("What insulin dose?")
        XCTAssertNil(model.conversation.last?.providerName)
        XCTAssertEqual(model.conversation.last?.response, model.diary.answer(for: .safetyBoundary))
        model.selectMode(.personal)
        XCTAssertNil(model.demoAI.client)
        XCTAssertTrue(model.conversation.isEmpty)
        XCTAssertFalse(model.demoAI.chatEnabled)
    }

    func testCloudFailureReturnsLocalEvidenceAndNeverAcceptsRemoteWrites() async throws {
        let model = AppModel(volatile: true)
        let client = try DemoAIClient(endpoint: "https://demo.invalid", token: "synthetic-only") { _ in
            throw URLError(.notConnectedToInternet)
        }
        model.demoAI.connect(client, host: "demo.invalid", diary: model.diary, status: .init(provider: "openai", bot: false))
        await model.askAssistant("Show today’s breakfast")
        XCTAssertTrue(model.conversation.last?.localFallback == true)
        XCTAssertEqual(model.conversation.last?.response.link, "Check meal time")
        let invalid = DemoAIReply(reply: "Saved", action: "saveMeal", provider: "openai", tools: ["read_demo_diary"])
        XCTAssertThrowsError(try invalid.answer(in: model.diary))
    }
}
