import XCTest
@testable import BetesBot

final class MealTimeLanguageTests: XCTestCase {
    func testExplicitLoggingCorrection() {
        let reply = "After the gym. Wait, that’s when I logged it. I ate 15 minutes before training."
        XCTAssertEqual(MealTimeLanguage.parse(reply), .minutesBefore(15))
        XCTAssertEqual(MealTimeLanguage.parse("I logged it at 9:30, but I ate at 07:45."), .clock(hour: 7, minute: 45))
    }

    func testRelativeToTraining() {
        let examples: [(String, TimingReply)] = [
            ("twenty minutes after my workout", .minutesAfter(20)),
            ("  I ate 15 min BEFORE TRAINING. ", .minutesBefore(15)),
            ("I had breakfast thirty-five minutes before the gym.", .minutesBefore(35)),
            ("1 minute after", .minutesAfter(1)),
            ("I started eating 25 mins after training", .minutesAfter(25)),
            ("fifteen minutes before", .minutesBefore(15))
        ]
        for (text, expected) in examples {
            XCTAssertEqual(MealTimeLanguage.parse(text), expected, text)
        }
    }

    func testClockTime() {
        let examples: [(String, Int, Int)] = [
            ("07:45", 7, 45), ("9:20 am", 9, 20), ("I ate at 9:20AM.", 9, 20),
            ("Breakfast was at 12:00 a.m.", 0, 0), ("12:05 PM", 12, 5),
            ("1:23 pm", 13, 23), ("I ate breakfast at 23:59", 23, 59), ("00:00", 0, 0)
        ]
        for (text, hour, minute) in examples {
            XCTAssertEqual(MealTimeLanguage.parse(text), .clock(hour: hour, minute: minute), text)
        }
    }

    func testExplicitUnknown() {
        for reply in ["I can’t remember", "I don't know", "Not sure", "Unknown", "I cannot recall."] {
            XCTAssertEqual(MealTimeLanguage.parse(reply), .unknown, reply)
        }
    }

    func testCannotChooseBetweenConflictingOrUncertainTimes() {
        for reply in [
            "", "After the gym", "before", "15", "at 7", "I logged it at 07:45", "my workout was at 8:00",
            "7:45 or 9:20", "I ate at 7:45 but maybe 9:20", "7:45?", "Not at 7:45", "I think it was 9:20",
            "15 or 20 minutes after training", "15 minutes before or after", "After the gym. I ate 15 min before.",
            "I ate 20 minutes after. I ate 15 minutes before.", "I can't remember, maybe 9:20am",
            "My glucose peaked at 09:20", "15 minutes after my glucose started rising",
            "25:00", "12:60", "00:20 AM", "13:45 pm", "07:4", "0 minutes before",
            "-15 minutes before", "1.5 minutes after", "9999999999999999999999999 minutes after"
        ] {
            XCTAssertEqual(MealTimeLanguage.parse(reply), .needsClarification, reply)
        }
    }
}
