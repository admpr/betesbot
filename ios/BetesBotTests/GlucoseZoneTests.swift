import XCTest
import SwiftUI
@testable import BetesBot

final class GlucoseZoneTests: XCTestCase {
    @MainActor
    func testRangeBadgesHaveReadableContrastInBothAppearances() {
        func linear(_ component: CGFloat) -> CGFloat {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        for appearance in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: appearance)
            func luminance(_ color: Color) -> CGFloat {
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
                let resolved = UIColor(color).resolvedColor(with: traits)
                XCTAssertTrue(resolved.getRed(&r, green: &g, blue: &b, alpha: nil))
                return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
            }
            for zone in [GlucoseZone.below, .within, .above] {
                let text = luminance(zone.ink)
                let background = luminance(zone.wash)
                let ratio = (max(text, background) + 0.05) / (min(text, background) + 0.05)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(zone.title) in appearance \(appearance.rawValue)")
            }
        }
    }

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

    func testRoundedNumbersCannotContradictTheZoneLabel() {
        func shown(_ value: Double, in range: ClosedRange<Double>?) -> String {
            Reading(id: "example", time: .now, mmol: value).displayValue(in: range)
        }
        XCTAssertEqual(shown(5.99, in: 6...7), 5.99.compact)
        XCTAssertEqual(shown(7.01, in: 6...7), 7.01.compact)
        XCTAssertEqual(shown(6.23, in: 6...7), 6.2.oneDecimal)
        XCTAssertEqual(shown(6.24, in: 6.23...7), 6.24.compact)
        XCTAssertEqual(shown(6.23, in: nil), 6.2.oneDecimal)
        let converted = 112.0 / 18
        XCTAssertEqual(shown(converted, in: 5...6.22), 6.222.formatted(.number.precision(.fractionLength(3))))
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
