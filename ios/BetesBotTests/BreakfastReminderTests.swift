import XCTest
@testable import BetesBot

final class BreakfastReminderTests: XCTestCase {
    let now = Date.now.at(10, 15)
    let watch = BreakfastWatch(recipeID: "test", servings: 1)

    private func makeDiary() -> Diary {
        var diary = Diary()
        diary.watch = watch
        diary.recipes = [Recipe(id: "test", name: "Synthetic oats", unit: "jar", carbs: 42)]
        return diary
    }

    private func breakfast(_ date: Date, _ timing: MealTiming) -> Entry {
        let meal = Meal(name: "Synthetic oats", period: .breakfast, carbs: 42, recipeID: "test", unit: "jar", timing: timing)
        return Entry(source: .recipe, time: date, details: .meal(meal))
    }

    func testOfferNeedsTwoDistinctMorningsAndNeverSchedulesItself() {
        var diary = makeDiary()
        diary.entries = [breakfast(now, .unknown), breakfast(now, .recorded),
                         breakfast(now.shifted(days: -7), .unknown), breakfast(now.shifted(days: -2), .confirmed)]
        XCTAssertFalse(diary.shouldOfferBreakfastReminder(now: now))
        diary.entries.append(breakfast(now.shifted(days: -3), .recorded))
        XCTAssertTrue(diary.shouldOfferBreakfastReminder(now: now))
        XCTAssertTrue(diary.notificationDates.isEmpty)
        diary.nextReminderOffer = now.shifted(days: 7)
        XCTAssertFalse(diary.shouldOfferBreakfastReminder(now: now))
        XCTAssertFalse(diary.shouldOfferBreakfastReminder(now: now.shifted(days: 8)))
    }

    func testOneTimeReminderDoesNotWriteFoodAndExpiresAtNoon() {
        var diary = makeDiary()
        let tomorrow = now.shifted(days: 1)
        XCTAssertFalse(diary.scheduleBreakfastReminder(at: now.at(14), for: watch.id, now: now))
        XCTAssertFalse(diary.scheduleBreakfastReminder(at: now.at(8), for: UUID(), now: now))
        XCTAssertTrue(diary.scheduleBreakfastReminder(at: now.at(8), for: watch.id, now: now))
        XCTAssertEqual(diary.notificationDates, [BreakfastReminder.notificationID: tomorrow.at(8)])
        XCTAssertFalse(diary.breakfastReminderDue(now: tomorrow.at(7, 59)))
        XCTAssertTrue(diary.breakfastReminderDue(now: tomorrow.at(8)))
        XCTAssertFalse(diary.breakfastReminderDue(now: tomorrow.at(12)))
        XCTAssertTrue(diary.entries.isEmpty)
        diary.clearInvalidChecks(now: tomorrow.at(12, 1))
        XCTAssertTrue(diary.notificationDates.isEmpty)
    }

    func testLoggingPauseAndDemoCancelOrPreventReminder() {
        var diary = makeDiary()
        XCTAssertTrue(diary.scheduleBreakfastReminder(at: now.at(8), for: watch.id, now: now))
        var paused = diary
        let date = now.shifted(days: 1).at(7, 35)
        diary.addMeal(breakfast(date, .confirmed), now: date)
        diary.clearInvalidChecks(now: date)
        XCTAssertNil(diary.breakfastReminder)
        XCTAssertTrue(diary.notificationDates.isEmpty)
        paused.watch?.setStatus(.paused, report: Comparison())
        paused.clearInvalidChecks(now: now)
        XCTAssertNil(paused.breakfastReminder)
        var demo = DemoDiary.make()
        let demoID = demo.watch!.id
        XCTAssertFalse(demo.scheduleBreakfastReminder(at: now.at(8), for: demoID, now: now))
        demo.reminderDates[DemoDiary.photoID] = now
        XCTAssertTrue(demo.notificationDates.isEmpty)
    }
}
