import XCTest
@testable import BetesBot

final class ComparisonTests: XCTestCase {
    let day = Date.now

    func testOneTraceSupportsBothAnswersAndUnknown() throws {
        var diary = DemoDiary.make(day: day)
        let original = diary.sensor
        let question = try XCTUnwrap(diary.pendingMorning)
        let initial = try XCTUnwrap(diary.timingRequest(for: question.id))
        XCTAssertEqual(diary.comparison.first, 0.8)
        XCTAssertEqual(diary.comparison.second, 1.4)
        XCTAssertEqual(diary.comparison.included.count, 6)

        XCTAssertTrue(diary.answer(initial, time: day.at(7, 45)))
        XCTAssertEqual(diary.comparison.mornings.first?.change, 2.2)
        XCTAssertEqual(diary.comparison.first, 1.4)
        XCTAssertEqual(diary.comparison.second, 1.4)
        let firstNote = diary.comparison.note
        let revise = try XCTUnwrap(diary.timingRequest(for: question.id, correction: true))
        XCTAssertTrue(diary.answer(revise, time: day.at(9, 20)))
        XCTAssertEqual(diary.comparison.mornings.first?.change, 0.4)
        XCTAssertEqual(diary.comparison.first, 0.8)
        XCTAssertEqual(diary.comparison.second, 1.0)
        XCTAssertNotEqual(firstNote, diary.comparison.note)

        let unknown = try XCTUnwrap(diary.timingRequest(for: question.id, correction: true))
        XCTAssertTrue(diary.answer(unknown, time: nil))
        XCTAssertFalse(diary.answer(initial, time: day.at(9, 20)))
        XCTAssertFalse(diary.answer(revise, time: day.at(9, 20)))
        XCTAssertNil(diary.timingRequest(for: question.id))
        XCTAssertNil(diary.pendingMorning)
        XCTAssertEqual(diary.comparison.included.count, 6)
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .timeUnknown)
        XCTAssertEqual(diary.entry(question.id)?.meal?.timing, .unknown)
        XCTAssertEqual(diary.entry(question.id)?.original.time, day.at(9, 30))
        XCTAssertEqual(diary.sensor, original)
        DemoDiary.addEarlierMorning(to: &diary)
        DemoDiary.addEarlierMorning(to: &diary)
        XCTAssertEqual(diary.comparison.mornings.count, 8)
        XCTAssertNil(diary.pendingMorning)
    }

    func testStagedDemoWaitsForWorkoutAndBothWindowsBeforeAsking() throws {
        var diary = DemoDiary.make(day: day, staged: true)
        diary.entries.append(Entry(source: .manual, time: day.at(12, 45), details: .glucose(6)))
        diary.entries.append(DemoDiary.photoEntry(day: day))
        diary.match(meal: DemoDiary.photoID, with: DemoDiary.nutritionID)
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .noWorkout)
        DemoDiary.addWorkout(to: &diary)
        XCTAssertEqual(DemoStep(diary), .readings)
        XCTAssertNil(diary.pendingMorning)
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .missingReadings)
        DemoDiary.addTrace(to: &diary)
        XCTAssertEqual(DemoStep(diary), .answer)
        XCTAssertEqual(diary.pendingMorning?.id, DemoDiary.photoID)
        diary.sensor.removeAll { $0.time > day.at(10) && $0.time < day.at(11) }
        XCTAssertNil(diary.pendingMorning)
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .missingReadings)
        diary.setMealTime(DemoDiary.photoID, to: day.at(9, 20))
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .missingReadings)
    }

    func testReusablePortionsRoundTripThroughTheQuestion() throws {
        for (portion, unit) in [(100.0, "g"), (250, "ml"), (0.3, "serving")] {
            let recipe = Recipe(name: "Example", unit: unit, carbs: 18 / portion, savedAmount: portion)
            var diary = DemoDiary.make(day: day)
            diary.recipes.append(recipe)
            let number = try XCTUnwrap(recipe.amount.compact.diaryNumber)
            XCTAssertEqual(number, portion)
            XCTAssertEqual(try XCTUnwrap(recipe.totalCarbs), 18, accuracy: 0.01)
            diary.watch = BreakfastWatch(recipeID: recipe.id, servings: number)
            var record = try XCTUnwrap(diary.entry("meal-0")?.value)
            record.details = .meal(Meal(name: recipe.name, period: .breakfast, carbs: 18,
                                        recipeID: recipe.id, servings: portion, unit: unit))
            diary.correct("meal-0", to: record)
            XCTAssertEqual(diary.comparison.included.first?.id, "meal-0")
            XCTAssertTrue(diary.watchDescription.contains(recipe.portion))
        }
    }

    func testMatchUsesImportedNutritionPreservesTimeAndCanBeUndone() throws {
        var diary = DemoDiary.make(day: day, staged: true)
        var photo = DemoDiary.photoEntry(day: day)
        var meal = try XCTUnwrap(photo.meal)
        meal.carbs = 45
        photo.value.details = .meal(meal)
        diary.entries.append(photo)
        diary.setMealTime(photo.id, to: day.at(7, 45))
        XCTAssertEqual(diary.possibleMatch(for: photo)?.id, DemoDiary.nutritionID)
        diary.match(meal: photo.id, with: DemoDiary.nutritionID)
        let linked = diary.entries(on: day)
        XCTAssertEqual(linked.count, 1)
        XCTAssertEqual(linked.first?.meal?.carbs, 48)
        XCTAssertEqual(linked.first?.time, day.at(7, 45))
        diary.match(meal: photo.id, with: nil)
        XCTAssertEqual(diary.entries(on: day).count, 2)
        XCTAssertEqual(diary.entry(photo.id)?.meal?.carbs, 45)
        XCTAssertEqual(diary.entry(photo.id)?.time, day.at(7, 45))
    }

    func testPortionCorrectionAndIrrelevantActivity() throws {
        var diary = DemoDiary.make(day: day)
        let report = diary.comparison
        diary.entries.append(Entry(source: .manual, time: day.at(19),
                                   details: .meal(Meal(name: "Soup", period: .dinner, carbs: nil))))
        XCTAssertEqual(report, diary.comparison)
        var archive = try XCTUnwrap(diary.entry("meal-0"))
        var meal = try XCTUnwrap(archive.meal)
        meal.servings = 2
        archive.value.details = .meal(meal)
        diary.correct(archive.id, to: archive.value)
        XCTAssertEqual(diary.comparison.included.count, 5)
        XCTAssertTrue(diary.comparison.excluded.contains { $0.outcome == .differentPortion })
    }

    func testStaleReplyCannotRestartOrEditAStoppedQuestion() throws {
        var diary = DemoDiary.make(day: day)
        let report = diary.comparison
        let request = try XCTUnwrap(diary.timingRequest(for: DemoDiary.photoID))
        diary.watch?.setStatus(.paused, report: report)
        DemoDiary.addEarlierMorning(to: &diary)
        XCTAssertEqual(diary.comparison, report)
        XCTAssertNil(diary.pendingMorning)
        diary.watch?.setStatus(.stopped, report: report)
        XCTAssertFalse(diary.answer(request, time: day.at(7, 45)))
        diary.watch?.setStatus(.active, report: report)
        XCTAssertFalse(diary.answer(request, time: day.at(7, 45)))
        XCTAssertEqual(diary.pendingMorning?.id, DemoDiary.photoID)
    }

    func testTwoVisibleBreakfastsAreNeverCountedAsOne() {
        var diary = DemoDiary.make(day: day)
        diary.match(meal: DemoDiary.photoID, with: nil)
        XCTAssertNil(diary.pendingMorning)
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .notComparable)
        diary.match(meal: DemoDiary.photoID, with: DemoDiary.nutritionID)
        XCTAssertNotNil(diary.pendingMorning)
        diary.entries.append(Entry(source: .recipe, time: day.at(8, 30),
                                   details: .meal(Meal(name: "Toast", period: .breakfast, carbs: 22, recipeID: "toast"))))
        XCTAssertNil(diary.pendingMorning)
        XCTAssertEqual(diary.comparison.excluded.first?.outcome, .notComparable)
    }

    func testConflictingSamplesDoNotDependOnImportOrder() throws {
        let samples = DemoDiary.make(day: day).readings(on: day)
        let mealTime = day.at(7, 45)
        let duplicate = Reading(id: "another-source", time: mealTime, mmol: 6.7)
        XCTAssertNotNil(samples.window(at: mealTime))
        XCTAssertNil(([duplicate] + samples).window(at: mealTime))
        XCTAssertNil((samples + [duplicate]).window(at: mealTime))
        XCTAssertNotNil((samples + [Reading(id: "identical", time: mealTime, mmol: 5.6)]).window(at: mealTime))
    }
}
