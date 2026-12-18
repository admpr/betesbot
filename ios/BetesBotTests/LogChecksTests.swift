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
            diary.resolveCheck("a", as: response, now: now.offset(minutes: 16))
            diary.addMeal(meal("a"), now: now)
            XCTAssertEqual(diary.reminderResponses["a"], response)
            XCTAssertEqual(diary.entries.count, 1)
            XCTAssertTrue(diary.reminderDates.isEmpty)
            XCTAssertNil(diary.pendingCheck(now: now.offset(minutes: 16)))
        }
    }

    func testRecheckAtSaveAfterExpiryAndAtMidnight() {
        var diary = Diary()
        diary.reminderMeal = .breakfast
        diary.addMeal(meal("a"), now: now)
        let injection = Entry(source: .manual, time: now,
                              details: .injection(Injection(name: "Fictional", units: 1)))
        XCTAssertFalse(diary.saveConfirmedInjection(injection, forCheck: "a", now: now))
        XCTAssertTrue(diary.canRespondToCheck("a", now: now.offset(minutes: 15)))
        let expired = now.offset(minutes: 135)
        XCTAssertFalse(diary.canRespondToCheck("a", now: expired))
        XCTAssertFalse(diary.saveConfirmedInjection(injection, forCheck: "a", now: expired))
        XCTAssertFalse(diary.resolveCheck("a", as: .elsewhere, now: expired))
        XCTAssertTrue(diary.reminderResponses.isEmpty)
        XCTAssertEqual(diary.entries.count, 1)
        diary.clearInvalidChecks(now: expired)
        XCTAssertTrue(diary.reminderDates.isEmpty)

        let late = now.at(23, 30)
        diary.addMeal(Entry(id: "late", source: .manual, time: late, details: meal("b").details), now: late)
        XCTAssertTrue(diary.canRespondToCheck("late", now: late.offset(minutes: 17)))
        XCTAssertFalse(diary.canRespondToCheck("late", now: late.offset(minutes: 31)))
    }

    func testConfirmedSaveClosesOnlyAnActiveCheckOnce() {
        var diary = Diary()
        diary.reminderMeal = .breakfast
        diary.addMeal(meal("a"), now: now)
        let active = now.offset(minutes: 18)
        let injection = Entry(source: .manual, time: now, details: .injection(Injection(name: "Example", units: 1)))
        XCTAssertFalse(diary.saveConfirmedInjection(meal("b"), forCheck: "a", now: active))
        XCTAssertTrue(diary.saveConfirmedInjection(injection, forCheck: "a", now: active))
        XCTAssertFalse(diary.saveConfirmedInjection(Entry(source: .manual, time: now, details: injection.details),
                                                    forCheck: "a", now: active))
        XCTAssertEqual(diary.entries.count, 2)
        XCTAssertEqual(diary.reminderResponses, ["a": .reviewed])
        XCTAssertTrue(diary.reminderDates.isEmpty)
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
