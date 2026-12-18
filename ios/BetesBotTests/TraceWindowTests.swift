import XCTest
@testable import BetesBot

final class TraceWindowTests: XCTestCase {
    let day = Date.now.at(7)

    func testSaveTimeHasNoMealPinAndUnknownHasNoTimeMarker() throws {
        var diary = DemoDiary.make(day: day)
        let window = TraceWindow(day: day, samples: diary.readings(on: day), hours: 6)
        let events = window.events(diary.entries(on: day), width: 292, height: 124)
        let saved = try XCTUnwrap(events.first { $0.id == DemoDiary.photoID })
        XCTAssertEqual(saved.kind, .saved)
        XCTAssertFalse(window.samples.contains { sample in
            saved.badge.contains(CGPoint(x: window.x(sample.time, width: 292), y: window.y(sample.mmol, height: 124)))
        })
        diary.setMealTime(DemoDiary.photoID, to: nil)
        XCTAssertEqual(window.events(diary.entries(on: day), width: 292, height: 124).map(\.id), [DemoDiary.workoutID])
    }

    func testNearbyMealAndWorkoutHaveSeparateLabelsAtTheSameTimesAcrossZoomLevels() throws {
        var diary = DemoDiary.make(day: day)
        diary.setMealTime(DemoDiary.photoID, to: day.at(7, 45))
        for width: CGFloat in [225, 285, 344] {
            for hours in [6, 12, 24] {
                let window = TraceWindow(day: day, samples: diary.readings(on: day), hours: hours)
                let events = window.events(diary.entries(on: day), width: width, height: 124)
                let meal = try XCTUnwrap(events.first { $0.id == DemoDiary.photoID })
                let activity = try XCTUnwrap(events.first { $0.id == DemoDiary.workoutID })
                XCTAssertEqual(meal.kind, .confirmed)
                XCTAssertEqual(meal.anchor.x, window.x(day.at(7, 45), width: width), accuracy: 0.001)
                XCTAssertEqual(activity.kind, .activity(from: window.x(day.at(8), width: width),
                                                       to: window.x(day.at(9), width: width)))
                XCTAssertFalse(meal.badge.intersects(activity.badge))
            }
        }
    }

    func testBlankIntervalsNeverBorrowASampleFromFarAway() {
        let a = Reading(id: "a", time: day, mmol: 5.2)
        let b = Reading(id: "b", time: day.offset(minutes: 50), mmol: 7.4)
        let window = TraceWindow(day: day, samples: [a, b], hours: 6)
        let missing = day.offset(minutes: 25)
        XCTAssertEqual(window.selection(near: missing), .missing(missing))
        XCTAssertNil(window.nearest(to: missing))
        XCTAssertEqual(window.selection(near: day.offset(minutes: 5)), .reading(a))
        XCTAssertEqual(window.pieces, [[a], [b]])
        XCTAssertEqual(window.gaps.first?.0, a.time)
        XCTAssertEqual(window.gaps.first?.1, b.time)
    }

    func testDiscordantSamplesBreakTheLineAndKeepBothSourceRecords() {
        let early = Reading(id: "e", time: day, mmol: 5.7)
        let a = Reading(id: "a", time: day.offset(minutes: 5), mmol: 6.0)
        let b = Reading(id: "b", time: a.time, mmol: 8.0)
        let late = Reading(id: "l", time: day.offset(minutes: 10), mmol: 6.7)
        for readings in [[early, a, b, late], [early, b, a, late]] {
            let window = TraceWindow(day: day, samples: readings, hours: 6)
            XCTAssertEqual(window.samples, [early, a, b, late])
            XCTAssertEqual(window.conflicts, [a.time])
            XCTAssertEqual(window.selection(near: a.time), .conflict(a.time))
            XCTAssertNil(window.nearest(to: b.time))
            XCTAssertEqual(window.pieces, [[early], [late]])
        }
        let same = Reading(id: "s", time: a.time, mmol: 6.0)
        let matched = TraceWindow(day: day, samples: [early, a, same, late], hours: 6)
        XCTAssertEqual(matched.samples.count, 4)
        XCTAssertTrue(matched.conflicts.isEmpty)
        XCTAssertEqual(matched.pieces, [[early, a, late]])
    }

    func testDayViewUsesLocalDayBoundaries() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Vienna"))
        let shortened = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 29)))
        let full = TraceWindow(day: shortened, samples: [], hours: 24, calendar: calendar)
        XCTAssertEqual(full.duration, 23 * 3600)
        XCTAssertEqual(full.start, shortened)
        XCTAssertEqual(full.end, shortened.shifted(days: 1, calendar: calendar))
        let extended = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 25)))
        XCTAssertEqual(TraceWindow(day: extended, samples: [], hours: 24, calendar: calendar).duration, 25 * 3600)
    }
}
