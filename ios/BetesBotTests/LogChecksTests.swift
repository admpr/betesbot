import XCTest
@testable import BetesBot

final class LogChecksTests: XCTestCase {
    let now = Date.now.at(9, 15)

    private func meal(_ id: String, minutesAgo: Int = 0, period: MealPeriod = .breakfast,
                      source: Source = .manual) -> Entry {
        Entry(id: id, source: source, time: now.offset(minutes: -minutesAgo),
              details: .meal(Meal(name: "Food", period: period, carbs: nil)))
    }

    func testCheckIsOptInForFreshChosenMealsAndNeverHistoricalData() {
        var diary = Diary()
        diary.addMeal(meal("opted-out"), now: now)
        diary.reminderMeal = .breakfast
        diary.addMeal(meal("too-old", minutesAgo: 120), now: now)
        diary.addMeal(meal("imported", source: .health("Food")), now: now)
        diary.addMeal(meal("different", period: .lunch), now: now)
        XCTAssertTrue(diary.reminderDates.isEmpty)
        diary.setMealTime("too-old", to: now)
        XCTAssertTrue(diary.reminderDates.isEmpty)
        diary.addMeal(meal("fresh"), now: now)
        XCTAssertNil(diary.pendingCheck(now: now))
        XCTAssertEqual(diary.pendingCheck(now: now.offset(minutes: 15))?.id, "fresh")
        XCTAssertNil(diary.pendingCheck(now: now.offset(minutes: 140)))
    }

    func testResponsesNeverAddAnInjectionOrReopenTheQuestion() {
        for response in [CheckResponse.elsewhere, .unsure] {
            var diary = Diary()
            diary.reminderMeal = .breakfast
            diary.addMeal(meal("a"), now: now)
            diary.resolveCheck("a", as: response)
            diary.addMeal(meal("a"), now: now)
            XCTAssertEqual(diary.reminderResponses["a"], response)
            XCTAssertEqual(diary.entries.count, 1)
            XCTAssertTrue(diary.reminderDates.isEmpty)
            XCTAssertNil(diary.pendingCheck(now: now.offset(minutes: 16)))
        }
    }

    func testConfirmedRecordOrOptOutCancelsCheck() {
        var diary = Diary()
        diary.reminderMeal = .breakfast
        diary.addMeal(meal("a"), now: now)
        let active = diary
        diary.entries.append(Entry(source: .manual, time: now,
                                   details: .injection(Injection(name: "Synthetic example", units: 1))))
        diary.clearInvalidChecks(now: now)
        XCTAssertTrue(diary.reminderDates.isEmpty)
        diary = active
        diary.reminderMeal = nil
        diary.clearInvalidChecks(now: now)
        XCTAssertTrue(diary.reminderDates.isEmpty)
    }

    func testNumericInputIsStrictAcrossDecimalSeparators() {
        for value in ["1.25", " 1,25 ", "1.25\n"] { XCTAssertEqual(value.diaryNumber, 1.25) }
        for value in ["2.1.1", "3,2,1", "4 units", "-4", "1.22222", "1e9", "NaN", ""] {
            XCTAssertNil(value.diaryNumber)
        }
    }
}
