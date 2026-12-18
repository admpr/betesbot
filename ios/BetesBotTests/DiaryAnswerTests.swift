import XCTest
@testable import BetesBot

final class DiaryAnswerTests: XCTestCase {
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
