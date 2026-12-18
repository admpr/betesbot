import XCTest
@testable import BetesBot

final class LibreReadingsTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testRollingWindowsMergeWithoutInflatingTheDiary() throws {
        let older = LibreSample(time: now.offset(minutes: -15), mmol: 5.3, trend: nil)
        let newest = LibreSample(time: now, mmol: 5.9, trend: 3)
        let first = try LibreReadings(.init(latest: newest, history: [newest, older, older]), now: now)
        let second = try LibreReadings(.init(latest: nil, history: [older, newest]), now: now)
        let key = UUID()
        var diary = Diary()
        diary.libreLink = LibreLink(patientID: "one", key: key)
        diary.accept(first, key: key)
        diary.accept(second, key: key)
        XCTAssertEqual(first.samples, second.samples)
        XCTAssertEqual(diary.readings.map(\.time), [older.time, newest.time])
        XCTAssertTrue(diary.readings.allSatisfy { $0.source == .libreLinkUp })
        XCTAssertEqual(first.current, newest)
        XCTAssertNil(second.current)
    }

    func testWrongKeyAndDemoRejectImports() throws {
        let batch = try LibreReadings(.init(latest: .init(time: now, mmol: 8, trend: 2), history: []), now: now)
        let key = UUID()
        var diary = Diary()
        diary.libreLink = LibreLink(patientID: "one", key: key)
        diary.accept(batch, key: UUID())
        diary.demoDay = now
        diary.accept(batch, key: key)
        XCTAssertNil(diary.linkedKey)
        XCTAssertTrue(diary.sensor.isEmpty)
    }

    func testConflictsStayVisibleAndNeverSupplyATrend() throws {
        let earlier = LibreSample(time: now.offset(minutes: -3), mmol: 6, trend: 4)
        let a = LibreSample(time: now, mmol: 7, trend: 3)
        let b = LibreSample(time: now, mmol: 5.5, trend: 5)
        let batch = try LibreReadings(.init(latest: a, history: [earlier, b]), now: now)
        let swapped = try LibreReadings(.init(latest: b, history: [earlier, a]), now: now)
        XCTAssertNil(batch.current)
        XCTAssertEqual(swapped.samples, batch.samples)
        XCTAssertEqual(TraceWindow(day: now, samples: batch.samples, hours: 24).selection(near: now), .conflict(now))
        let outOfOrder = try LibreReadings(.init(latest: earlier, history: [a]), now: now)
        XCTAssertNil(outOfOrder.current)
    }

    func testStaleHistoryFutureAndNonNumericValues() throws {
        let old = LibreSample(time: now.offset(minutes: -1500), mmol: 7, trend: 2)
        let future = LibreSample(time: now.offset(minutes: 1), mmol: 6, trend: 2)
        let bad = LibreSample(time: now, mmol: .nan, trend: nil)
        let input = try LibreReadings(.init(latest: old, history: [old, future, bad]), now: now)
        XCTAssertNil(input.current)
        XCTAssertTrue(input.samples.isEmpty)
        for invalid in [future, bad] {
            XCTAssertThrowsError(try LibreReadings(.init(latest: invalid, history: []), now: now))
        }
    }

    func testLegacyDiaryAndDisconnectedLinkContainNoAccountDetails() throws {
        var diary = Diary()
        let old = try JSONEncoder().encode(diary)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("libreLink"))
        diary = try JSONDecoder().decode(Diary.self, from: old)
        let key = UUID()
        let owner = "profile-not-for-serialization"
        diary.libreLink = LibreLink(patientID: owner, key: key)
        let batch = try LibreReadings(.init(latest: .init(time: now, mmol: 5.6, trend: 3), history: []), now: now)
        diary.accept(batch, key: key)
        diary.unlinkLibre()
        let encoded = try JSONEncoder().encode(diary)
        let copy = try JSONDecoder().decode(Diary.self, from: encoded)
        XCTAssertEqual(copy, diary)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains(owner))
        XCTAssertNil(copy.linkedKey)
        XCTAssertEqual(copy.libreLink?.matches(owner), true)
        XCTAssertEqual(copy.libreLink?.matches("someone-else"), false)
    }
}
