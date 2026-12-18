import Foundation
import XCTest
@testable import BetesBot

final class LibreViewReaderTests: XCTestCase {
    private let header = "Device Timestamp,Record Type,Historic Glucose mmol/L,Scan Glucose mmol/L"

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func parse(_ csv: String) throws -> GlucoseImport {
        try LibreViewReader.parse(Data(csv.utf8), calendar: utc)
    }

    func testPreambleEscapingUnitsAndDeduplication() throws {
        let csv = """
        Glucose Data,Generated on,12-27-2025 15:40 UTC
        "Device","Serial Number","Device Timestamp","Record Type","Historic Glucose mg/dL","Scan Glucose mg/dL","Notes","Strip Glucose mg/dL"
        "Reader, A","SYNTHETIC","01-02-2025 01:05 PM",1,,108,"comma, ""quote""
        and a new line",
        Reader,SYNTHETIC,01-21-2025 12:00 AM,0,90,,,
        Reader,SYNTHETIC,01-02-2025 01:05 PM,0,108,,,
        Reader,SYNTHETIC,01-21-2025 12:00 AM,0,90,,,
        Reader,SYNTHETIC,01-20-2025 03:00 PM,2,,,,120
        """
        let data = Data(("\u{FEFF}" + csv.replacingOccurrences(of: "\n", with: "\r\n")).utf8)
        let result = try LibreViewReader.parse(data, calendar: utc)
        XCTAssertEqual(result.skippedRows, 2)
        XCTAssertEqual(result.readings.map(\.mmol), [6, 6, 5])
        XCTAssertEqual(result.readings.first?.time, try Date("2025-01-02T13:05:00Z", strategy: .iso8601))
        XCTAssertEqual(result.readings.last?.time, try Date("2025-01-21T00:00:00Z", strategy: .iso8601))
        XCTAssertEqual(Set(result.readings.map(\.id)).count, 3)
        XCTAssertFalse(result.readings.contains { $0.id.contains("SYNTHETIC") })
        let again = try parse(csv.replacingOccurrences(of: "SYNTHETIC", with: "REPLACED"))
        XCTAssertEqual(result.readings, again.readings)
    }

    func testEuropeanFormatUsesEntireFileDespitePhoneLocale() throws {
        let csv = """
        sep=;
        "Gerätezeitstempel";"Aufzeichnungstyp";"Glukosewert-Verlauf mmol/L";"Glukose-Scan mmol/L"
        "04.05.2025 7:00";0;"5,3";
        "23.04.2025 22:30:45";1;;"6,2"
        """
        var calendar = Calendar(identifier: .buddhist)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Vienna"))
        let data = try XCTUnwrap(csv.data(using: .utf16))
        let result = try LibreViewReader.parse(data, calendar: calendar)
        XCTAssertEqual(result.skippedRows, 0)
        XCTAssertEqual(result.readings.map(\.mmol), [6.2, 5.3])
        XCTAssertEqual(result.readings.first?.time, try Date("2025-04-23T20:30:45Z", strategy: .iso8601))
        XCTAssertEqual(result.readings.last?.time, try Date("2025-05-04T05:00:00Z", strategy: .iso8601))
    }

    func testTabSeparatedReorderedColumnsWithoutRecordType() throws {
        let csv = """
        Scan Glucose (mmol/L)\tDevice Timestamp\tHistoric Glucose (mmol/L)
        5.5\t2025-01-14 08:15\t
        \t2025-01-14 08:00\t5.4
        6.1\t2025-01-14 08:30\t6.2
        """
        let result = try parse(csv)
        XCTAssertEqual(result.readings.map(\.mmol), [5.4, 5.5])
        XCTAssertEqual(result.skippedRows, 1)
    }

    func testMalformedAndNonGlucoseRowsCannotProduceReadings() throws {
        let result = try parse("""
        \(header)
        2025-02-29 12:00,0,5,
        2025-02-20,0,5,
        2025-02-20 24:00,0,5,
        2025-02-20 12:00,0,NaN,
        2025-02-20 12:00,0,HI,
        2025-02-20 12:00,0,-1,
        2025-02-20 12:00,0,180,
        2025-02-20 12:00,0,5,7,
        2025-02-20 12:00,1,7,
        2025-02-20 12:00,6,7,
        2025-02-20 12:00,0
        2025-02-20 12:00,0,"5,7",
        """)
        XCTAssertEqual(result.readings.map(\.mmol), [5.7])
        XCTAssertEqual(result.skippedRows, 11)
    }

    func testSkipsMissingAndRepeatedLocalHours() throws {
        var vienna = utc
        vienna.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Vienna"))
        let csv = """
        \(header)
        2025-03-30 02:15,0,6,
        2025-10-26 02:15,0,7,
        2025-10-26 03:15,0,8,
        """
        let result = try LibreViewReader.parse(Data(csv.utf8), calendar: vienna)
        XCTAssertEqual(result.readings.map(\.mmol), [8])
        XCTAssertEqual(result.skippedRows, 2)
    }

    func testDateOrderRequiresConsistentEvidence() throws {
        let ambiguous = "\(header)\n01/02/2025 08:15,0,6,"
        XCTAssertThrowsError(try parse(ambiguous)) {
            XCTAssertEqual($0 as? LibreViewReader.Failure, .ambiguousDates)
        }
        XCTAssertThrowsError(try parse(ambiguous + "\n25.01.2025 09:00,0,6,")) {
            XCTAssertEqual($0 as? LibreViewReader.Failure, .ambiguousDates)
        }
        let mixed = ambiguous + "\n01/25/2025 08:15,0,6,\n25/01/2025 09:00,0,6,"
        XCTAssertThrowsError(try parse(mixed)) {
            XCTAssertEqual($0 as? LibreViewReader.Failure, .conflictingDates)
        }
        let dayFirst = try LibreViewReader.parse(Data(ambiguous.utf8), calendar: utc, dateOrder: .dayFirst)
        let monthFirst = try LibreViewReader.parse(Data(ambiguous.utf8), calendar: utc, dateOrder: .monthFirst)
        XCTAssertEqual(dayFirst.readings.first?.time, try Date("2025-02-01T08:15:00Z", strategy: .iso8601))
        XCTAssertEqual(monthFirst.readings.first?.time, try Date("2025-01-02T08:15:00Z", strategy: .iso8601))
        XCTAssertThrowsError(try LibreViewReader.parse(Data(mixed.utf8), calendar: utc, dateOrder: .dayFirst)) {
            XCTAssertEqual($0 as? LibreViewReader.Failure, .conflictingDates)
        }
        let same = try parse("\(header)\n04/04/2025 08:15,0,6,")
        XCTAssertEqual(same.readings.first?.time, try Date("2025-04-04T08:15:00Z", strategy: .iso8601))
    }

    func testExplicitFileErrors() {
        let cases: [(String, LibreViewReader.Failure)] = [
            ("", .missingColumns),
            ("Device Timestamp,Strip Glucose mg/dL,Ketone mmol/L", .missingColumns),
            ("Device Timestamp,Historic Glucose", .unsupportedUnits),
            ("\(header)\n\"unfinished", .malformedCSV),
            ("\(header)\nnot a date,0,5,", .noReadings)
        ]
        for (text, failure) in cases {
            XCTAssertThrowsError(try parse(text)) { XCTAssertEqual($0 as? LibreViewReader.Failure, failure) }
        }
        XCTAssertThrowsError(try LibreViewReader.parse(Data([0xFF, 0x80]))) {
            XCTAssertEqual($0 as? LibreViewReader.Failure, .invalidEncoding)
        }
    }
}
