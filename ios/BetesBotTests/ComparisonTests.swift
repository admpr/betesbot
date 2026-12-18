import XCTest
@testable import BetesBot

final class ComparisonTests: XCTestCase {
    let day = Date.now

    func testOneTraceSupportsBothAnswersAndUnknown() throws {
        var diary = DemoDiary.make(day: day)
        let original = diary.sensor
        let question = try XCTUnwrap(diary.pendingMorning)
        let run = try XCTUnwrap(diary.watch?.id)
        XCTAssertEqual(diary.comparison.first, 0.8)
        XCTAssertEqual(diary.comparison.second, 1.4)
        XCTAssertEqual(diary.comparison.included.count, 6)

        XCTAssertTrue(diary.answer(morning: question.id, run: run, time: day.at(7, 45)))
        XCTAssertEqual(diary.comparison.mornings.first?.change, 2.2)
        XCTAssertEqual(diary.comparison.first, 1.4)
        XCTAssertEqual(diary.comparison.second, 1.4)
        let firstNote = diary.comparison.note
        XCTAssertTrue(diary.answer(morning: question.id, run: run, time: day.at(9, 20)))
        XCTAssertEqual(diary.comparison.mornings.first?.change, 0.4)
        XCTAssertEqual(diary.comparison.first, 0.8)
        XCTAssertEqual(diary.comparison.second, 1.0)
        XCTAssertNotEqual(firstNote, diary.comparison.note)

        XCTAssertTrue(diary.answer(morning: question.id, run: run, time: nil))
        XCTAssertNil(diary.pendingMorning)
        XCTAssertEqual(diary.comparison.included.count, 6)
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .timeUnknown)
        XCTAssertEqual(diary.entry(question.id)?.meal?.timing, .unknown)
        XCTAssertEqual(diary.entry(question.id)?.original.time, day.at(9, 30))
        XCTAssertEqual(diary.sensor, original)
        DemoDiary.addEarlierMorning(to: &diary)
        DemoDiary.addEarlierMorning(to: &diary)
        XCTAssertEqual(diary.comparison.mornings.count, 8)
        XCTAssertNil(diary.pendingMorning)
    }

    func testStagedDemoWaitsForWorkoutAndBothWindowsBeforeAsking() throws {
        var diary = DemoDiary.make(day: day, staged: true)
        diary.entries.append(DemoDiary.photoEntry(day: day))
        diary.match(meal: DemoDiary.photoID, with: DemoDiary.nutritionID)
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .noWorkout)
        DemoDiary.addWorkout(to: &diary)
        XCTAssertNil(diary.pendingMorning)
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .missingReadings)
        DemoDiary.addTrace(to: &diary)
        XCTAssertEqual(diary.pendingMorning?.id, DemoDiary.photoID)
        diary.sensor.removeAll { $0.time > day.at(10) && $0.time < day.at(11) }
        XCTAssertNil(diary.pendingMorning)
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .missingReadings)
        diary.setMealTime(DemoDiary.photoID, to: day.at(9, 20))
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .missingReadings)
    }

    func testMatchUsesImportedNutritionPreservesTimeAndCanBeUndone() throws {
        var diary = DemoDiary.make(day: day, staged: true)
        var photo = DemoDiary.photoEntry(day: day)
        var meal = try XCTUnwrap(photo.meal)
        meal.carbs = 45
        photo.value.details = .meal(meal)
        diary.entries.append(photo)
        diary.setMealTime(photo.id, to: day.at(7, 45))
        XCTAssertEqual(diary.possibleMatch(for: photo)?.id, DemoDiary.nutritionID)
        diary.match(meal: photo.id, with: DemoDiary.nutritionID)
        let linked = diary.entries(on: day)
        XCTAssertEqual(linked.count, 1)
        XCTAssertEqual(linked.first?.meal?.carbs, 48)
        XCTAssertEqual(linked.first?.time, day.at(7, 45))
        diary.match(meal: photo.id, with: nil)
        XCTAssertEqual(diary.entries(on: day).count, 2)
        XCTAssertEqual(diary.entry(photo.id)?.meal?.carbs, 45)
        XCTAssertEqual(diary.entry(photo.id)?.time, day.at(7, 45))
    }

    func testPortionCorrectionAndIrrelevantActivity() throws {
        var diary = DemoDiary.make(day: day)
        let report = diary.comparison
        diary.entries.append(Entry(source: .manual, time: day.at(19),
                                   details: .meal(Meal(name: "Soup", period: .dinner, carbs: nil))))
        XCTAssertEqual(report, diary.comparison)
        var archive = try XCTUnwrap(diary.entry("meal-0"))
        var meal = try XCTUnwrap(archive.meal)
        meal.servings = 2
        archive.value.details = .meal(meal)
        diary.correct(archive.id, to: archive.value)
        XCTAssertEqual(diary.comparison.included.count, 5)
        XCTAssertTrue(diary.comparison.excluded.contains { $0.outcome == .differentPortion })
    }

    func testStaleReplyCannotRestartOrEditAStoppedQuestion() throws {
        var diary = DemoDiary.make(day: day)
        let report = diary.comparison
        let run = try XCTUnwrap(diary.watch?.id)
        diary.watch?.setStatus(.paused, report: report)
        DemoDiary.addEarlierMorning(to: &diary)
        XCTAssertEqual(diary.comparison, report)
        XCTAssertNil(diary.pendingMorning)
        diary.watch?.setStatus(.stopped, report: report)
        XCTAssertFalse(diary.answer(morning: DemoDiary.photoID, run: run, time: day.at(7, 45)))
        diary.watch?.setStatus(.active, report: report)
        XCTAssertFalse(diary.answer(morning: DemoDiary.photoID, run: run, time: day.at(7, 45)))
        XCTAssertEqual(diary.pendingMorning?.id, DemoDiary.photoID)
    }
}
