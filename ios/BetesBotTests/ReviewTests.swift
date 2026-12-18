import XCTest
@testable import BetesBot

final class ReviewTests: XCTestCase {
    @MainActor
    func testDemoActionsRequireTheCurrentStepAndNeverRunInPrivateMode() throws {
        let model = AppModel(volatile: true, staged: true)
        let day = try XCTUnwrap(model.diary.demoDay)
        DemoStep.readings.advance(in: model)
        XCTAssertFalse(model.diary.hasDemoTrace)
        model.change(nil) { diary in
            diary.entries.append(DemoDiary.photoEntry(day: day))
            diary.match(meal: DemoDiary.photoID, with: DemoDiary.nutritionID)
        }
        DemoStep.workout.advance(in: model)
        let first = model.diary
        DemoStep.workout.advance(in: model)
        XCTAssertEqual(model.diary, first)
        DemoStep.readings.advance(in: model)
        XCTAssertEqual(model.diary.pendingMorning?.id, DemoDiary.photoID)
        model.selectMode(.personal)
        for action in [DemoStep.photo, .link, .workout, .readings, .answer, .review] {
            action.advance(in: model)
        }
        XCTAssertEqual(model.diary, Diary())
        XCTAssertNil(model.modal)
        XCTAssertTrue(model.path.isEmpty)
    }

    @MainActor
    func testDiaryChangesDriveOnlyRelevantReviews() throws {
        let model = AppModel(volatile: true, staged: true)
        let day = try XCTUnwrap(model.diary.demoDay)
        model.change("Photo") { diary in
            diary.entries.append(DemoDiary.photoEntry(day: day))
            diary.match(meal: DemoDiary.photoID, with: DemoDiary.nutritionID)
        }
        XCTAssertEqual(model.diary.watch?.reviews?.first?.decision, .wait)
        model.change("Workout") { DemoDiary.addWorkout(to: &$0) }
        XCTAssertEqual(model.diary.watch?.reviews?.first?.decision, .wait)
        XCTAssertNil(model.diary.pendingMorning)
        model.change("History") { DemoDiary.addTrace(to: &$0) }
        let watch = try XCTUnwrap(model.diary.watch)
        XCTAssertEqual(watch.reviews?.map(\.decision), [.ask, .wait, .wait])
        XCTAssertEqual(watch.reviews?.map(\.trigger), ["History", "Workout", "Photo"])

        model.change("Import again") { DemoDiary.addTrace(to: &$0) }
        model.change("Dinner") { diary in
            diary.addMeal(Entry(source: .manual, time: day.at(19, 30),
                                details: .meal(Meal(name: "Soup", period: .dinner, carbs: nil))))
        }
        XCTAssertEqual(watch, model.diary.watch)
        let question = try XCTUnwrap(model.diary.timingRequest(for: DemoDiary.photoID))
        model.change("Confirmed") { $0.answer(question, time: day.at(7, 45)) }
        XCTAssertEqual(model.diary.watch?.reviews?.first?.decision, .include)
        XCTAssertTrue(model.diary.comparison.mediansMatch)
        model.change("Late import") { DemoDiary.addEarlierMorning(to: &$0) }
        XCTAssertNil(model.diary.pendingMorning)
        XCTAssertEqual(model.diary.watch?.reviews?.first?.decision, .include)
        XCTAssertEqual(model.diary.watch?.previous?.included.count, 7)
        XCTAssertEqual(model.diary.comparison.included.count, 8)
    }

    @MainActor
    func testUnknownAndPausedReviewsStayQuiet() throws {
        let model = AppModel(volatile: true)
        let request = try XCTUnwrap(model.diary.timingRequest(for: DemoDiary.photoID))
        model.change("Unknown") { $0.answer(request, time: nil) }
        XCTAssertEqual(model.diary.watch?.reviews?.first?.decision, .exclude)
        let report = model.diary.comparison
        let events = model.diary.watch?.reviews
        model.change { $0.watch?.setStatus(.paused, report: report) }
        model.change("Late sync") { DemoDiary.addEarlierMorning(to: &$0) }
        XCTAssertEqual(model.diary.watch?.reviews, events)
        XCTAssertEqual(model.diary.comparison, report)
        model.change { $0.watch?.setStatus(.active, report: report) }
        XCTAssertEqual(model.diary.watch?.reviews?.first?.decision, .include)
        XCTAssertEqual(model.diary.watch?.previous, report)
        XCTAssertNil(model.diary.pendingMorning)
        model.selectMode(.personal)
        XCTAssertNil(model.diary.watch)
        XCTAssertTrue(model.diary.entries.isEmpty)
    }

    func testReviewHistoryIsBoundedAndFollowsCorrections() throws {
        var diary = DemoDiary.make()
        let day = try XCTUnwrap(diary.demoDay)
        for i in 0..<18 {
            let previous = diary.comparison
            diary.setMealTime(DemoDiary.photoID, to: i.isMultiple(of: 2) ? day.at(7, 45) : day.at(9, 20))
            diary.recordReview(after: previous, trigger: "Change \(i)")
        }
        XCTAssertEqual(diary.watch?.reviews?.count, 12)
        XCTAssertEqual(diary.watch?.reviews?.first?.decision, .revise)
        XCTAssertEqual(diary.watch?.reviews?.first?.trigger, "Change 17")
        XCTAssertEqual(diary.watch?.reviews?.last?.trigger, "Change 6")
    }
}
