import XCTest
@testable import BetesBot

final class DiaryAnswerTests: XCTestCase {
    func testSuggestionListFollowsAvailableEvidenceAndTheStateOfTheQuestion() throws {
        XCTAssertTrue(Diary().suggestions().isEmpty)
        var diary = DemoDiary.make()
        XCTAssertEqual(Array(diary.suggestions().prefix(3)), [.yesterday, .exception, .visit])
        XCTAssertFalse(diary.suggestions().contains(.compare))
        diary.setMealTime(DemoDiary.photoID, to: try XCTUnwrap(diary.demoDay).at(7, 45))
        XCTAssertEqual(Array(diary.suggestions().prefix(3)), [.yesterday, .evidence, .visit])
        XCTAssertFalse(diary.suggestions().contains(.exception))
        let snapshot = diary.comparison
        diary.watch?.setStatus(.paused, report: snapshot)
        XCTAssertTrue(diary.suggestions().contains(.compare))
        for prompt in diary.suggestions() + [.exception] {
            XCTAssertNotEqual(DiaryLanguage.classifyLocally(prompt.question), .unsupported)
        }
    }

    func testChatCorrectionIsOnlyAProposalForTheOriginalQuestion() throws {
        var diary = DemoDiary.make()
        let unchanged = diary
        let day = try XCTUnwrap(diary.demoDay)
        let prior = diary.answer(for: .breakfastToday)
        let request = try XCTUnwrap(diary.timingRequest(for: DemoDiary.photoID))
        let correction = "After the gym. Wait, that’s when I logged it. I ate 15 minutes before training."
        let answer = diary.mealTimeAnswer(to: correction, following: prior)
        XCTAssertEqual(answer?.page, .timing(request, proposal: .at(day.at(7, 45))))
        XCTAssertEqual(diary.mealTimeAnswer(to: "I can’t remember", following: prior)?.page,
                       .timing(request, proposal: .unknown))
        XCTAssertEqual(diary.mealTimeAnswer(to: "I ate 20 minutes after training", following: nil)?.page,
                       .timing(request, proposal: .at(day.at(9, 20))))
        XCTAssertNil(diary.mealTimeAnswer(to: "I can’t remember", following: nil))
        XCTAssertNil(diary.mealTimeAnswer(to: "I ate at 07:45 or 09:20", following: prior))
        XCTAssertNil(diary.proposal(for: request, reply: .minutesBefore(600)))
        XCTAssertNil(diary.proposal(for: request, reply: .clock(hour: 24, minute: 0)))
        XCTAssertEqual(diary, unchanged)
        XCTAssertTrue(diary.answer(request, time: nil))
        XCTAssertNil(diary.mealTimeAnswer(to: correction, following: prior)?.page)
        XCTAssertNil(diary.proposal(for: request, reply: .clock(hour: 9, minute: 20)))
    }

    func testReadPromptsUseTheActualDiary() throws {
        var diary = DemoDiary.make()
        let before = diary
        let yesterday = diary.answer(for: .breakfastYesterday)
        XCTAssertEqual(yesterday.page, .record("meal-5"))
        XCTAssertEqual(yesterday.pair.count, 2)
        XCTAssertEqual(yesterday.pair[1].mmol - yesterday.pair[0].mmol, 1.8, accuracy: 0.001)
        let request = try XCTUnwrap(diary.timingRequest(for: DemoDiary.photoID))
        XCTAssertEqual(diary.answer(for: .breakfastToday).page, .timing(request))
        let exception = diary.answer(for: .showException)
        XCTAssertEqual(exception.page, .record("meal-4"))
        XCTAssertEqual(exception.pair.last?.time.timeIntervalSince(try XCTUnwrap(exception.pair.first).time), 7200)
        XCTAssertEqual(diary.answer(for: .prepareVisitNote).page, .prepareNote)
        XCTAssertEqual(diary, before)
        diary.setMealTime(DemoDiary.photoID, to: try XCTUnwrap(diary.demoDay).at(7, 45))
        XCTAssertFalse(diary.canAnswer(request))
        XCTAssertEqual(diary.answer(for: .showException).page, .investigation)
        XCTAssertEqual(diary.answer(for: .breakfastToday).page, .record(DemoDiary.photoID))
    }

    func testPrivateDiaryCannotSuggestThePhotoOrInventGlucose() {
        let diary = Diary()
        XCTAssertTrue(diary.answer(for: .breakfastToday).pair.isEmpty)
        XCTAssertEqual(diary.answer(for: .photoMeal).page, .meal(nil))
        XCTAssertNil(diary.answer(for: .safetyBoundary).page)
        XCTAssertNil(diary.answer(for: .unsupportedRestDays).report)
        XCTAssertTrue(diary.rangeDays.isEmpty)
    }

    func testRangeReviewIsOptInAndDemoOnly() {
        var diary = DemoDiary.make()
        let original = diary.comparison
        diary.reviewRange = 4...8
        XCTAssertFalse(diary.rangeDays.flatMap(\.outliers).isEmpty)
        XCTAssertTrue(diary.rangeNote.contains("Review of available readings"))
        XCTAssertEqual(diary.comparison, original)
        var personal = Diary()
        personal.reviewRange = 4...8
        personal.sensor = diary.sensor
        XCTAssertTrue(personal.rangeNote.isEmpty)
    }
}
