import XCTest
@testable import BetesBot

final class GlucoseHistoryTests: XCTestCase {
    func testCalendarDaysMatchAFullScanAcrossBothViennaClockChanges() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Vienna"))
        for (month, day, hours) in [(3, 29, 23), (10, 25, 25)] {
            let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
            let nextDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: start))
            XCTAssertEqual(nextDay.timeIntervalSince(start), Double(hours * 3600))
            var diary = Diary()
            for minute in stride(from: -30, through: hours * 60 + 30, by: 5) {
                let time = start.addingTimeInterval(Double(minute * 60))
                diary.sensor.append(Reading(id: "source-\(minute)", time: time, mmol: 6.5))
            }
            // Entries are deliberately not in time order. Keep duplicates at the lower boundary.
            for time in [nextDay, start.offset(minutes: 150), start.offset(minutes: -1), start] {
                diary.entries.append(Entry(source: .manual, time: time, details: .glucose(6.6)))
            }
            let readings = diary.readings(on: start, calendar: calendar)
            let expected = diary.readings.filter { $0.time >= start && $0.time < nextDay }
            XCTAssertEqual(readings, expected)
            XCTAssertEqual(readings.count, hours * 12 + 2)
            XCTAssertEqual(readings.first?.time, start)
            XCTAssertEqual(readings.last?.time, nextDay.offset(minutes: -5))
            XCTAssertEqual(diary.glucose.latest, diary.readings.last)
        }
    }

    func testEmptyManualAndSensorOnlyDays() {
        let start = Date.now.at(0)
        var diary = Diary()
        XCTAssertTrue(diary.readings(on: start).isEmpty)
        XCTAssertNil(diary.glucose.latest)
        let item = Entry(source: .manual, time: start.at(11), details: .glucose(7))
        diary.entries = [item]
        XCTAssertEqual(diary.glucose.latest?.id, item.id)
        let reading = Reading(id: "yesterday", time: start.offset(minutes: -10), mmol: 7.5)
        diary.sensor = [reading]
        XCTAssertEqual(diary.readings(on: start).map(\.id), [item.id])
        XCTAssertEqual(diary.glucose.latest?.id, item.id)
        XCTAssertEqual(diary.readings(on: reading.time), [reading])
        XCTAssertTrue(diary.readings(on: start.shifted(days: 1)).isEmpty)
        diary.entries.removeAll()
        XCTAssertEqual(diary.glucose.latest, reading)
    }

    func testLargeUnrelatedHistoryLeavesComparisonAndSelectedDayUnchanged() {
        let demo = DemoDiary.make()
        let today = demo.demoDay!
        var diary = demo
        var earlier: [Reading] = []
        let first = today.shifted(days: -7)
        for i in 1...25_920 {
            earlier.append(Reading(id: "history-\(i)", time: first.offset(minutes: -i * 5), mmol: 6.5))
        }
        diary.sensor = earlier.reversed() + diary.sensor
        XCTAssertEqual(diary.comparison, demo.comparison)
        XCTAssertEqual(diary.readings(on: today), demo.readings(on: today))
        XCTAssertEqual(diary.glucose.latest, demo.glucose.latest)
    }
}
