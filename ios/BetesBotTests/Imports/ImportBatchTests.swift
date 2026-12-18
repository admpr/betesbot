import XCTest
@testable import BetesBot

final class ImportBatchTests: XCTestCase {
    func testRepeatImportKeepsLocalChangesAndNeverSchedulesChecks() throws {
        var diary = Diary()
        diary.reminderMeal = .breakfast
        let date = Date.now.at(9)
        let batch = ImportBatch.health(HealthImport(
            workouts: [.init(id: "gym", start: date, end: date.offset(minutes: 27), name: "Run", source: "Watch")],
            carbs: [
                .init(id: "a", time: date, grams: 40, source: "Food", isDailyTotal: false),
                .init(id: "b", time: date.at(0), grams: 140, source: "Food", isDailyTotal: true)
            ]
        ))
        XCTAssertEqual(diary.apply(batch), 3)
        XCTAssertEqual(diary.entry("a")?.meal?.timing, .recorded)
        XCTAssertEqual(diary.entry("a")?.meal?.period, .other)
        XCTAssertEqual(diary.entry("b")?.details, .dailyTotal(140))
        diary.setMealTime("a", to: date.at(7, 45))
        let previous = diary
        XCTAssertEqual(diary.apply(batch), 0)
        XCTAssertEqual(diary, previous)
        XCTAssertTrue(diary.reminderDates.isEmpty)
        XCTAssertEqual(batch.latest, date)
    }

    func testOverlappingExportsSortAndDeduplicate() {
        let date = Date.now
        var diary = Diary()
        let early = ImportedGlucose(id: "early", time: date, mmol: 5.2)
        let late = ImportedGlucose(id: "late", time: date.offset(minutes: 15), mmol: 6.1)
        let overlap = ImportBatch.libre(.init(readings: [early, late], skippedRows: 0))
        XCTAssertEqual(diary.apply(.libre(.init(readings: [late], skippedRows: 0))), 1)
        XCTAssertEqual(diary.apply(overlap), 1)
        XCTAssertEqual(diary.apply(overlap), 0)
        XCTAssertEqual(diary.sensor.map(\.id), ["early", "late"])
        var demo = DemoDiary.make()
        let original = demo
        XCTAssertEqual(demo.apply(overlap), 0)
        XCTAssertEqual(demo, original)
    }
}
