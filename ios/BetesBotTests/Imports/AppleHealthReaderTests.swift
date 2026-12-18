import Foundation
import HealthKit
import XCTest
@testable import BetesBot

/// Synthetic, unsaved samples only. These tests never request access to a health store.
final class AppleHealthReaderTests: XCTestCase {
    private func sample(start: Date, end: Date) -> HKQuantitySample {
        HKQuantitySample(
            type: HKQuantityType(.dietaryCarbohydrates),
            quantity: HKQuantity(unit: .gramUnit(with: .milli), doubleValue: 12_500),
            start: start, end: end,
            metadata: [HKMetadataKeyTimeZone: "Europe/Vienna"]
        )
    }

    func testIndividualMidnightEntryPreservesSourceIdentityAndTime() throws {
        let start = try Date("2025-03-29T23:00:00Z", strategy: .iso8601)
        let input = sample(start: start, end: start)
        let result = try XCTUnwrap(AppleHealthReader.carbohydrateEntry(input, source: "Test source"))
        XCTAssertEqual(result.time, start)
        XCTAssertEqual(result.grams, 12.5, accuracy: 0.0001)
        XCTAssertEqual(result.source, "Test source")
        XCTAssertTrue(result.id.contains(input.uuid.uuidString))
        XCTAssertFalse(result.isDailyTotal)
    }

    func testOnlyFullLocalDaysCountIncludingDaylightSavingTransitions() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        for (start, end, expected) in [
            ("2025-03-29T23:00:00Z", "2025-03-30T22:00:00Z", true),
            ("2025-10-25T22:00:00Z", "2025-10-26T22:59:59Z", true),
            ("2025-10-25T22:00:00Z", "2025-10-26T22:00:00Z", false),
            ("2025-03-29T12:00:00Z", "2025-03-30T12:00:00Z", false)
        ] {
            let input = try sample(start: Date(start, strategy: .iso8601), end: Date(end, strategy: .iso8601))
            let result = AppleHealthReader.carbohydrateEntry(input, source: "Test", calendar: calendar)
            XCTAssertEqual(result?.isDailyTotal, expected)
        }
    }

    func testWorkoutNameHasNeutralFallback() {
        XCTAssertEqual(AppleHealthReader.activityName(.cycling), "Cycling")
        XCTAssertEqual(AppleHealthReader.activityName(.other), "Workout")
    }

    func testInvalidWindowFailsBeforeAccessingHealthKit() async {
        let date = Date(timeIntervalSince1970: 0)
        do {
            _ = try await AppleHealthReader.read(from: date, to: date)
            XCTFail("Accepted an empty date interval")
        } catch {
            XCTAssertEqual(error as? AppleHealthReader.Failure, .invalidInterval)
        }
    }
}
