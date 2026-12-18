import XCTest

@MainActor
final class DiaryFlowTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func start(_ args: [String] = []) {
        app.launchArguments = ["-demo-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_AT"] + args
        app.launch()
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let control = id.hasPrefix("tab.")
            ? app.tabBars.buttons[String(id.dropFirst(4))].firstMatch
            : app.buttons[id].firstMatch
        XCTAssertTrue(control.exists || control.waitForExistence(timeout: 5), "Missing control \(id)", file: file, line: line)
        for _ in 0..<3 where !control.isHittable {
            if control.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
        }
        XCTAssertTrue(control.isHittable, "Inaccessible control \(id)", file: file, line: line)
        if id.hasPrefix("tab.") {
            // Tap the center of the native glass tab, away from the adjacent tabs' overlapping edges.
            control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.18)
        } else {
            control.tap()
        }
    }

    private func check(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let matching = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text))
        XCTAssertTrue(matching.firstMatch.waitForExistence(timeout: 5), "Missing text \(text)", file: file, line: line)
    }

    private func capture(_ name: String) {
        // Wait for the sheet and selection transitions to settle in the captured frame.
        RunLoop.current.run(until: Date().addingTimeInterval(0.65))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func fill(_ id: String, _ value: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = app.descendants(matching: .any).matching(identifier: id).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4), "Missing field \(id)", file: file, line: line)
        field.tap()
        field.typeText(value)
    }

    func testReturningFromMatchDoesNotCreateAnotherMeal() {
        start(["-staged"])
        tap("addEntry")
        tap("addMeal")
        tap("recipe.oats")
        tap("saveEntry")
        check("Is this the same meal?")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["saveEntry"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["saveEntry"].label, "Save correction")
        tap("saveEntry")
        tap("confirmMatch")
        XCTAssertTrue(app.buttons["addEntry"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'entry.'")).count, 1)
    }

    func testUncertainLogCheckAddsNothing() {
        start()
        tap("tab.Settings")
        tap("reminders")
        tap("previewCheck")
        capture("LogCheck")
        tap("notSure")
        check("Left unknown")
        check("None recorded")
        XCTAssertFalse(app.buttons["checkInjection"].exists)
        tap("Done")
        XCTAssertTrue(app.buttons["addEntry"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'entry.'")).count, 2)
    }

    func testInjectionRequiresExplicitConfirmation() {
        start()
        tap("tab.Settings")
        tap("reminders")
        tap("previewCheck")
        tap("checkInjection")
        fill("insulinName", "Fictional")
        fill("insulinUnits", "1")
        tap("saveEntry")
        capture("InjectionReview")
        tap("editInjection")
        XCTAssertTrue(app.buttons["saveEntry"].exists)
        tap("saveEntry")
        tap("confirmInjection")
        XCTAssertTrue(app.buttons["addEntry"].waitForExistence(timeout: 5))
        let injection = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Fictional'")).firstMatch
        XCTAssertTrue(injection.waitForExistence(timeout: 4))
        capture("ConfirmedLog")
        XCTAssertTrue(injection.isHittable)
    }

    func testAssistantClosesOldFollowUpAfterUnknown() {
        start()
        tap("tab.Assistant")
        fill("assistantQuery", "What happened after breakfast today?")
        tap("sendQuestion")
        tap("answerAction")
        tap("unknownTime")
        tap("confirmTime")
        check("morning excluded")
        tap("Close")
        check("Check-in closed")
        XCTAssertFalse(app.buttons["answerAction"].exists)
    }

    func testTypedTimingReplyIsReviewedBeforeSaving() {
        start()
        tap("breakfastCheck")
        tap("otherTime")
        fill("timeReply", "I ate 15 minutes before training")
        tap("parseTime")
        XCTAssertTrue(app.buttons["confirmTime"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["confirmTime"].label.contains("07:45"))
        tap("confirmTime")
        check("The difference disappeared")
    }

    func testDemoLinkRequiresCurrentCodeThenManualConfirmation() throws {
        start()
        tap("tab.Settings")
        tap("demoControls")
        tap("pairReply")
        let code = app.staticTexts["demoCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        let oldCode = code.label
        tap("newDemoCode")
        let activeCode = code.label
        XCTAssertNotEqual(oldCode, activeCode)
        capture("DemoCode")
        let base = "betesbot://demo/breakfast?v=1&answer=0920&code="
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: base + oldCode)))
        check("That reply didn’t match")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: base + activeCode)))
        check("Review your answer")
        XCTAssertTrue(app.buttons["confirmTime"].label.contains("09:20"))
        capture("PairedReply")
        tap("confirmTime")
        check("The comparison changed")
    }

    func testDemoLinkCannotBypassLeavingTheInvitationScreen() throws {
        start()
        tap("tab.Settings")
        tap("demoControls")
        tap("pairReply")
        let code = app.staticTexts["demoCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        let link = try XCTUnwrap(URL(string: "betesbot://demo/breakfast?v=1&answer=0745&code=\(code.label)"))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["pairReply"].waitForExistence(timeout: 5))
        XCUIDevice.shared.system.open(link)
        tap("advanceDemo")
        check("When did you eat?")
        XCTAssertFalse(app.buttons["confirmTime"].exists)
    }

    func testChatReplyCanBeReviewedOrDismissed() {
        start()
        tap("tab.Assistant")
        fill("assistantQuery", "I ate 20 minutes after training")
        tap("sendQuestion")
        check("I understood 09:20")
        capture("ChatReply")
        tap("answerAction")
        check("Review your answer")
        XCTAssertTrue(app.buttons["confirmTime"].label.contains("09:20"))
        tap("Close")
        tap("tab.Diary")
        XCTAssertTrue(app.buttons["breakfastCheck"].waitForExistence(timeout: 5))
    }

    func testFictionalRangeExamplesCanBeAddedToTheNote() {
        start()
        tap("tab.Insights")
        tap("rangeReview")
        tap("demoRange")
        tap("runReview")
        check("readings outside")
        capture("RangeReview")
        tap("rangeToNote")
        check("Review of available readings")
        capture("RangeNote")
        tap("saveNote")
    }

    func testChosenChartRangeCanBeCleared() {
        start()
        XCTAssertFalse(app.buttons["openChart"].label.contains("range"))
        tap("tab.Insights")
        tap("rangeReview")
        tap("demoRange")
        tap("runReview")
        check("readings outside")
        tap("Close")
        tap("tab.Diary")
        XCTAssertTrue(app.buttons["openChart"].label.contains("In range"))
        capture("WithinRange")
        tap("openChart")
        capture("RangeHistory")
        tap("chartColors")
        tap("disableRange")
        check("Demo range")
        app.navigationBars.buttons.firstMatch.tap()
        tap("Close")
        XCTAssertFalse(app.buttons["openChart"].label.contains("range"))
    }

    func testInspectingReadingsUpdatesBothColorAndLabel() {
        start()
        tap("openChart")
        tap("chartColors")
        fill("range.Lower", "6")
        fill("range.Upper", "7")
        tap("runReview")
        check("readings outside")
        app.navigationBars.buttons.firstMatch.tap()
        check("In range")
        let plot = app.descendants(matching: .any)["interactivePlot"]
        plot.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap()
        check("Below range")
        XCTAssertTrue((plot.value as? String)?.contains("Below range") == true)
        capture("LowReading")
        plot.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5)).tap()
        check("Above range")
        XCTAssertTrue((plot.value as? String)?.contains("Above range") == true)
        capture("HighReading")
        tap("resetPlot")
        check("In range")
        tap("Close")
        capture("ChosenColors")
    }

    func testPrivateColorsAreOptionalAndHaveNoPreset() {
        start()
        tap("tab.Settings")
        tap("switchDiary")
        tap("addEntry")
        tap("addGlucose")
        fill("glucoseValue", "6,3")
        tap("saveEntry")
        XCTAssertTrue(app.buttons["openChart"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["openChart"].label.contains("range"))
        tap("openChart")
        tap("chartColors")
        check("Your range")
        XCTAssertFalse(app.buttons["demoRange"].exists)
        capture("PrivateChartColors")
        fill("range.Lower", "4")
        fill("range.Upper", "6")
        tap("runReview")
        check("Above range")
        tap("Close")
        XCTAssertTrue(app.buttons["openChart"].label.contains("Above range"))
        capture("AboveRange")
        tap("openChart")
        tap("chartColors")
        tap("disableRange")
        check("Glucose history")
        tap("Close")
        XCTAssertFalse(app.buttons["openChart"].label.contains("range"))
    }

    func testLoggingWorkoutGlucoseAndEditingVisitQuestions() {
        start()
        tap("addEntry")
        capture("AddEntry")
        tap("addWorkout")
        fill("workoutName", "Cycling")
        fill("duration", "35")
        tap("saveEntry")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Cycling'")).firstMatch.waitForExistence(timeout: 5))
        tap("addEntry")
        tap("addGlucose")
        fill("glucoseValue", "6,3")
        tap("saveEntry")
        let newReading = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Glucose reading'")).firstMatch
        XCTAssertTrue(newReading.waitForExistence(timeout: 5))
        capture("FourEntries")
        XCTAssertTrue(newReading.isHittable)
        app.swipeUp()
        XCTAssertTrue(app.buttons["entry.seventh-breakfast"].isHittable)
        app.swipeDown()
        capture("BackAtTop")
        XCTAssertTrue(app.buttons["chooseDay"].isHittable)
        tap("tab.Insights")
        tap("visitNote")
        fill("visitQuestions", "Ask about breakfast.")
        tap("saveNote")
        tap("visitNote")
        let questions = app.descendants(matching: .any).matching(identifier: "visitQuestions").firstMatch
        XCTAssertTrue(questions.waitForExistence(timeout: 4))
        XCTAssertTrue((questions.value as? String)?.contains("Ask about breakfast") == true)
    }

    func testTwoJarsAreOneMealAndDifferentFromTheSavedPortion() {
        start(["-staged"])
        tap("demoPrompt")
        tap("photoPortion.2")
        XCTAssertTrue(app.buttons["photoPortion.2"].label.contains("96 g carbs"))
        tap("confirmPhoto")
        let meal = app.buttons["entry.seventh-breakfast"]
        XCTAssertTrue(meal.waitForExistence(timeout: 4))
        XCTAssertTrue(meal.label.contains("96 g carbs"))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier == 'entry.seventh-breakfast'")).count, 1)
        XCTAssertFalse(app.buttons["confirmMatch"].exists)
    }

    func testUnrecognizedMealRemainsUnconfirmedWithoutImportMatch() {
        start(["-staged"])
        tap("demoPrompt")
        tap("photoRecipe")
        tap("Other food")
        fill("photoName", "Homemade bowl")
        tap("confirmPhoto")
        check("Is this the same meal?")
        tap("keepSeparate")
        let meal = app.buttons["entry.seventh-breakfast"]
        XCTAssertTrue(meal.waitForExistence(timeout: 4))
        XCTAssertTrue(meal.label.contains("Carbs unconfirmed"))
        XCTAssertFalse(app.buttons["breakfastCheck"].exists)
    }

    func testPhotoToVisitNote() {
        start(["-staged"])
        capture("StartPhoto")
        tap("demoPrompt")
        tap("photoPortion.1")
        capture("Photo")
        tap("confirmPhoto")
        check("Is this the same meal?")
        capture("Match")
        tap("confirmMatch")
        XCTAssertTrue(app.buttons["demoPrompt"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["demoPrompt"].label.contains("Add 08:00 workout"))
        capture("AddTraining")
        tap("demoPrompt")
        XCTAssertTrue(app.buttons["demoPrompt"].label.contains("Import glucose history"))
        capture("Replay")
        tap("demoPrompt")
        XCTAssertTrue(app.buttons["breakfastCheck"].waitForExistence(timeout: 4))
        capture("AfterImport")
        tap("breakfastCheck")
        tap("beforeTraining")
        capture("MealSelected")
        tap("confirmTime")
        check("The difference disappeared")
        capture("NewComparison")
        tap("updatedNote")
        check("For my next visit")
        capture("VisitNote")
        tap("saveNote")
        tap("tab.Settings")
        tap("demoControls")
        tap("syncEighth")
        check("Breakfast before or after training?")
        capture("Eighth")
        tap("reviewHistory")
        check("How the answer evolved")
        check("An earlier breakfast arrived")
        check("Asked about meal time")
        capture("History")
    }

    func testPresentationCalendarAndExit() {
        start()
        tap("diaryMode")
        tap("presentMonth")
        tap("presentSamples")
        tap("monthDay.-1")
        check("Demo insulin")
        capture("SampleHistory")
        tap("diaryMode")
        tap("presentMonth")
        tap("endPresentation")
        XCTAssertTrue(app.buttons["breakfastCheck"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["monthDay.-1"].exists)
    }

    func testDemoAIConnectionIsInDemoControls() {
        start()
        tap("tab.Settings")
        tap("demoControls")
        tap("demoAISetup")
        check("Demo connection")
        XCTAssertFalse(app.buttons["connectDemoAI"].isEnabled)
    }

    func testAssistantOpensAnException() {
        start()
        tap("tab.Assistant")
        capture("Assistant")
        tap("ask.exception")
        check("still counted")
        capture("Exception")
        tap("answerAction")
        check("Two hours after eating")
        capture("Evidence")
    }

    func testInsightsAndPausing() {
        start()
        tap("tab.Insights")
        capture("Insights")
        tap("viewEvidence")
        check("Breakfast & training")
        capture("Investigation")
        tap("Close")
        tap("manageWatch")
        capture("Manage")
        tap("toggleWatch")
        tap("tab.Diary")
        XCTAssertFalse(app.buttons["breakfastCheck"].exists)
    }

    func testInspectTheMiddleChanges() {
        start()
        tap("tab.Insights")
        tap("median.breakfast")
        check("The middle change is")
        capture("OddMedian")
        tap("median.breakfast")
        tap("tab.Diary")
        tap("breakfastCheck")
        tap("beforeTraining")
        tap("confirmTime")
        tap("median.breakfast")
        check("The middle changes")
        capture("EvenMedian")
    }

    func testPrivateModeDoesNotDisplayDemoRecords() {
        start()
        tap("tab.Settings")
        capture("Settings")
        tap("switchDiary")
        check("Start your diary")
        XCTAssertFalse(app.buttons["entry.seventh-breakfast"].exists)
        capture("Private")
        tap("firstImport")
        XCTAssertTrue(app.buttons["importCSV"].waitForExistence(timeout: 4))
        tap("Close")
        tap("tab.Settings")
        tap("sources")
        check("Data sources")
        capture("Sources")
    }

    func testReadOnlyHealthSyncCanBeStoppedWithoutLosingEntries() {
        start()
        tap("tab.Settings")
        tap("switchDiary")
        tap("firstImport")
        capture("HealthSources")
        tap("healthOptions")
        tap("readHealth")
        XCTAssertTrue(app.buttons["connectHealth"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["saveImport"].exists)
        capture("HealthPreview")
        tap("connectHealth")
        XCTAssertTrue(app.buttons["entry.sample-lift"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["entry.sample-meal"].exists)
        tap("tab.Settings")
        tap("sources")
        tap("healthOptions")
        check("Last checked")
        capture("HealthStatus")
        tap("refreshHealth")
        tap("stopHealth")
        tap("Stop and keep entries")
        XCTAssertTrue(app.buttons["healthOptions"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["healthOptions"].label.contains("Sync on open"))
        app.navigationBars["Data sources"].buttons.firstMatch.tap()
        tap("Close")
        XCTAssertTrue(app.buttons["entry.sample-lift"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'entry.sample-'")).count, 2)
    }

    private func startFollower(_ args: [String] = []) {
        start(args)
        tap("tab.Settings")
        tap("switchDiary")
        tap("firstImport")
        tap("openLibre")
        let signIn = app.buttons["signInLibre"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 4))
        XCTAssertFalse(signIn.isEnabled)
        capture("FollowerLogin")
        let permission = app.switches["librePermission"].firstMatch
        XCTAssertTrue(permission.waitForExistence(timeout: 3))
        if !permission.isHittable { app.swipeUp() }
        permission.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        fill("libreEmail", "test@example.invalid")
        fill("librePassword", "sample")
        if app.keyboards.buttons["Done"].firstMatch.exists { app.keyboards.buttons["Done"].firstMatch.tap() }
        tap("signInLibre")
        check("Sample profile")
        capture("FollowerConfirm")
        tap("confirmLibre")
        XCTAssertTrue(app.buttons["openChart"].waitForExistence(timeout: 5))
    }

    func testFollowerIsPrivateAndCanDisconnect() {
        startFollower()
        let card = app.buttons["openChart"]
        XCTAssertTrue(card.label.contains("LibreLinkUp"))
        XCTAssertTrue(card.label.contains("Rising"))
        capture("FreshReading")
        tap("openChart")
        tap("chartLibre")
        check("Connected")
        capture("FollowerStatus")
        tap("refreshLibre")
        tap("disconnectLibre")
        tap("Disconnect and keep readings")
        tap("Close")
        XCTAssertTrue(card.waitForExistence(timeout: 4))
        XCTAssertTrue(card.label.contains("Saved"))
        XCTAssertFalse(card.label.contains("Rising"))
        tap("tab.Settings")
        tap("switchDiary")
        XCTAssertTrue(app.buttons["breakfastCheck"].waitForExistence(timeout: 4))
        XCTAssertFalse(card.label.contains("LibreLinkUp"))
    }

    func testDelayedFollowerDoesNotShowTrend() {
        startFollower(["-delayed-fixture"])
        let card = app.buttons["openChart"]
        XCTAssertTrue(card.label.contains("Delayed"))
        XCTAssertFalse(card.label.contains("Rising"))
        capture("DelayedReading")
    }

    func testReclassifyOneMealWithoutChangingTheTrace() {
        start()
        capture("Diary")
        tap("breakfastCheck")
        capture("Timing")
        XCTAssertFalse(app.buttons["confirmTime"].exists)
        tap("beforeTraining")
        capture("Before")
        tap("confirmTime")
        check("The difference disappeared")
        let title = app.staticTexts["resultTitle"]
        XCTAssertTrue((title.value as? String)?.contains("both groups") == true)
        let trace = app.descendants(matching: .any)["confirmedTrace"]
        XCTAssertTrue(trace.label.contains("07:45"))
        XCTAssertTrue(trace.label.contains("09:45"))
        capture("Equal")
        tap("changeAnswer")
        tap("afterTraining")
        tap("confirmTime")
        check("The comparison changed")
        XCTAssertTrue((title.value as? String)?.contains("with a workout first") == true)
        XCTAssertTrue(trace.label.contains("09:20"))
        XCTAssertTrue(trace.label.contains("11:20"))
        capture("After")
        tap("changeAnswer")
        tap("unknownTime")
        tap("confirmTime")
        check("morning excluded")
        XCTAssertFalse(trace.exists)
        capture("Unknown")
        tap("Close")
        XCTAssertTrue(app.buttons["entry.seventh-breakfast"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["breakfastCheck"].exists)
    }

    func testConfirmedMealAndWorkoutRemainVisibleOnTheSameTrace() {
        start()
        tap("breakfastCheck")
        tap("beforeTraining")
        tap("confirmTime")
        check("The difference disappeared")
        tap("Close")
        let breakfast = app.buttons["entry.seventh-breakfast"]
        XCTAssertTrue(breakfast.waitForExistence(timeout: 4))
        XCTAssertTrue(breakfast.label.contains("07:45"))
        capture("ConfirmedDay")
        tap("openChart")
        capture("ConfirmedHistory")
    }

    func testChartAndDatePicker() {
        start()
        tap("openChart")
        check("Glucose history")
        capture("Glucose")
        let plot = app.descendants(matching: .any).matching(identifier: "interactivePlot").firstMatch
        XCTAssertTrue(plot.waitForExistence(timeout: 4))
        plot.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).tap()
        tap("resetPlot")
        tap("24h")
        plot.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.45)).tap()
        check("No reading here")
        capture("Gap")
        tap("Close")
        app.buttons["openChart"].swipeRight()
        capture("PreviousDay")
        XCTAssertFalse(app.navigationBars["Glucose history"].exists)
        XCTAssertFalse(app.buttons["breakfastCheck"].exists)
        tap("chooseDay")
        check("Choose a day")
        tap("Go to today")
        XCTAssertTrue(app.buttons["breakfastCheck"].waitForExistence(timeout: 5))
    }
}
