import XCTest
@testable import BetesBot

final class DemoReplySessionTests: XCTestCase {
    let now = Date.now

    private func link(_ session: DemoReplySession, _ answer: String = "0745") throws -> URL {
        try XCTUnwrap(URL(string: "betesbot://demo/breakfast?v=1&code=\(session.code)&answer=\(answer)"))
    }

    func testReplyCanOnlyProposeOneTimeOrUnknownAndNeverEditsTheDiary() throws {
        let diary = DemoDiary.make()
        let original = diary
        let day = try XCTUnwrap(diary.demoDay)
        for (value, expected): (String, MealTimeProposal) in [
            ("0745", .at(day.at(7, 45))), ("0920", .at(day.at(9, 20))),
            ("0815", .at(day.at(8, 15))), ("unknown", .unknown)
        ] {
            var session = try XCTUnwrap(DemoReplySession(diary: diary, now: now))
            let url = try link(session, value)
            XCTAssertEqual(session.receive(url, diary: diary, now: now), expected)
            XCTAssertTrue(session.used)
            XCTAssertNil(session.receive(url, diary: diary, now: now))
            XCTAssertEqual(diary, original)
        }
    }

    func testMalformedAndAmbiguousLinksLeaveTheValidCodeAvailable() throws {
        let diary = DemoDiary.make()
        var session = try XCTUnwrap(DemoReplySession(diary: diary))
        let good = try link(session)
        let base = "betesbot://demo/breakfast"
        let query = "?v=1&code=\(session.code)&answer=0745"
        for raw in [
            "https://demo/breakfast" + query, "betesbot://demo:80/breakfast" + query,
            "betesbot://x@demo/breakfast" + query, "betesbot://other/breakfast" + query,
            "betesbot://demo/other" + query, base + query + "#fragment", base + query + "&answer=0920",
            base + query + "&text=anything", base + query + "&code=\(session.code)",
            base + "?v=2&code=\(session.code)&answer=0745", base + "?v=1&code=INVALID&answer=0745",
            base + "?v=1&code=\(session.code)", base + "?v=1&v=1&answer=0745",
            base + "?v=1&code=\(session.code)&answer=%30000"
        ] {
            let url = try XCTUnwrap(URL(string: raw))
            XCTAssertNil(session.receive(url, diary: diary), raw)
        }
        for value in ["", "074", "2400", "1267", "07:45", "-100", "+105", "０７４５", "I ate", "07.5"] {
            let url = try link(session, value)
            XCTAssertNil(session.receive(url, diary: diary), value)
        }
        XCTAssertFalse(session.used)
        XCTAssertNotNil(session.receive(good, diary: diary))
    }

    func testWindowIsTenMinutesAndDoesNotSurviveAClockRollback() throws {
        let diary = DemoDiary.make()
        var session = try XCTUnwrap(DemoReplySession(diary: diary, now: now))
        let url = try link(session)
        XCTAssertNil(session.receive(url, diary: diary, now: now.addingTimeInterval(-1)))
        XCTAssertNil(session.receive(url, diary: diary, now: now.addingTimeInterval(600)))
        XCTAssertNotNil(session.receive(url, diary: diary, now: now.addingTimeInterval(599)))
    }

    func testPrivateOrIncompleteDiaryCannotStartOrReceiveADemoReply() throws {
        var diary = DemoDiary.make()
        var session = try XCTUnwrap(DemoReplySession(diary: diary))
        let url = try link(session)
        diary.demoDay = nil
        XCTAssertNil(DemoReplySession(diary: diary))
        XCTAssertNil(session.receive(url, diary: diary))
        XCTAssertNil(DemoReplySession(diary: DemoDiary.make(staged: true)))
    }

    func testPreviousCodeCannotAnswerAfterEditResetOrRestart() throws {
        var diary = DemoDiary.make()
        var session = try XCTUnwrap(DemoReplySession(diary: diary))
        let url = try link(session)
        var edited = diary
        edited.setMealTime(DemoDiary.photoID, to: nil)
        XCTAssertNil(session.receive(url, diary: edited))
        XCTAssertNil(DemoReplySession(diary: edited))
        XCTAssertNil(session.receive(url, diary: DemoDiary.make()))
        let report = diary.comparison
        diary.watch?.setStatus(.paused, report: report)
        XCTAssertNil(session.receive(url, diary: diary))
        diary.watch?.setStatus(.active, report: report)
        XCTAssertNil(session.receive(url, diary: diary))
    }
}
