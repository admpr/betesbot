import XCTest
@testable import BetesBot

final class GlucoseZoneTests: XCTestCase {
    func testBothEndpointsAreIncludedAndEveryStateHasATextLabel() {
        let span = 5.25...7.25
        XCTAssertEqual(GlucoseZone(5.24, range: span), .below)
        XCTAssertEqual(GlucoseZone(5.25, range: span), .within)
        XCTAssertEqual(GlucoseZone(7.25, range: span), .within)
        XCTAssertEqual(GlucoseZone(7.26, range: span), .above)
        let zones: [GlucoseZone] = [.below, .within, .above]
        XCTAssertEqual(zones.map(\.title), ["Below range", "In range", "Above range"])
        XCTAssertEqual(Set(zones.map(\.symbol)).count, 3)
    }

    func testChartPreferenceIsSeparateFromDemoExamplesAndSurvivesReopening() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let storage = DiaryStorage(directory: home)
        defer { try? FileManager.default.removeItem(at: home) }
        var diary = Diary()
        var demo = DemoDiary.make()
        XCTAssertNil(diary.chartRange)
        XCTAssertNil(demo.chartRange)
        let sample = try XCTUnwrap(demo.readings.last)
        XCTAssertNil(diary.zone(for: sample))
        diary.sensor = [sample]
        diary.displayRange = 7...10
        demo.reviewRange = 4...8
        try storage.write(diary, mode: .personal)
        try storage.write(demo, mode: .demo)
        let reopened = try storage.read(.personal)
        XCTAssertEqual(reopened.zone(for: sample), .below)
        XCTAssertTrue(reopened.rangeDays.isEmpty)
        XCTAssertTrue(reopened.rangeNote.isEmpty)
        XCTAssertEqual(try storage.read(.demo).zone(for: sample), .within)
        demo.reviewRange = nil
        diary.displayRange = nil
        XCTAssertNil(demo.zone(for: sample))
        XCTAssertNil(diary.zone(for: sample))
    }

    func testReviewCountsDistinctUnambiguousValuesAndSkipsMissingPeriods() throws {
        let day = Calendar.current.startOfDay(for: .now)
        let readings = [(0, 3.5), (0, 3.5), (5, 5), (5, 9.0), (65, 6), (1440 + 100, 8.5)]
        var diary = Diary()
        diary.demoDay = day
        diary.sensor = readings.enumerated().map { index, pair in
            Reading(id: String(index), time: day.offset(minutes: pair.0), mmol: pair.1)
        }
        let range = 4.25...8.25
        diary.reviewRange = range
        let days = diary.rangeDays
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days.last?.gaps.count, 1)
        XCTAssertEqual(days.last?.conflicts, 1)
        let counts = RangeCounts(days: days, range: range)
        XCTAssertEqual(counts.below, 1)
        XCTAssertEqual(counts.within, 1)
        XCTAssertEqual(counts.above, 1)
        XCTAssertEqual(counts.total, 3)
        XCTAssertEqual(counts.outside, days.flatMap(\.outliers).count)
        XCTAssertTrue(diary.rangeNote.contains(range.lowerBound.compact))
        XCTAssertTrue(diary.rangeNote.contains("conflicting timestamps excluded"))
    }
}
