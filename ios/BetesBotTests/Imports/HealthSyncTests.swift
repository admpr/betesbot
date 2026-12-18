import XCTest
@testable import BetesBot

private actor HealthTestSource: HealthSource {
    let available = true
    private(set) var accessRequests: [Bool] = []
    private var suspended: CheckedContinuation<Void, Never>?
    private var started: CheckedContinuation<Void, Never>?
    var shouldPause = false

    func pauseNext() { shouldPause = true }
    func waitForRead() async {
        if suspended == nil { await withCheckedContinuation { started = $0 } }
    }
    func finish() { suspended?.resume(); suspended = nil }

    func changes(since cursor: HealthCursor, until end: Date, authorize: Bool) async throws -> HealthChanges {
        accessRequests.append(authorize)
        if shouldPause {
            shouldPause = false
            await withCheckedContinuation {
                suspended = $0
                started?.resume()
                started = nil
            }
        }
        let initial = cursor.workouts == nil
        var next = cursor
        next.workouts = Data([initial ? 1 : 2])
        next.carbs = Data([3])
        let training = HealthWorkout(id: "gym", start: cursor.start, end: cursor.start.offset(minutes: 50),
                                     name: "Strength training", source: "LIFTAG")
        let snack = HealthCarbs(id: "snack", time: cursor.start.offset(minutes: 60), grams: 18,
                                source: "Kalorické Tabuľky", isDailyTotal: false)
        return HealthChanges(records: .init(workouts: [training], carbs: initial ? [] : [snack]), next: next)
    }
}

final class HealthSyncTests: XCTestCase {
    @MainActor func testOptInResumesBothCursorsWithoutPromptOrDayChange() async throws {
        let source = HealthTestSource()
        let model = AppModel(volatile: true, healthSync: HealthSync(source: source))
        model.selectMode(.personal)
        let preview = try await model.health.preview(days: 7, in: model)
        XCTAssertEqual(model.diary, Diary())
        XCTAssertTrue(model.health.save(preview, automatic: true, in: model))
        let archived = try JSONEncoder().encode(model.diary)
        let restored = try JSONDecoder().decode(Diary.self, from: archived)
        let link = try XCTUnwrap(restored.healthLink)
        XCTAssertEqual(link.cursor.workouts, Data([1]))
        XCTAssertEqual(link.cursor.carbs, Data([3]))
        let selected = model.day.shifted(days: -2)
        model.day = selected
        for _ in 0..<2 { await model.health.refresh(linkID: link.id, in: model) }
        XCTAssertEqual(model.day, selected)
        XCTAssertEqual(model.diary.entries.map(\.id), ["gym", "snack"])
        XCTAssertEqual(model.diary.healthLink?.cursor.workouts, Data([2]))
        XCTAssertEqual(model.diary.entry("snack")?.meal?.timing, .recorded)
        XCTAssertTrue(model.diary.reminderDates.isEmpty)
        let authorizations = await source.accessRequests
        XCTAssertEqual(authorizations, [true, false, false])
    }

    @MainActor func testSingleImportAndDemoNeverStartSyncOrReuseOldReview() async throws {
        let source = HealthTestSource()
        let model = AppModel(volatile: true, healthSync: HealthSync(source: source))
        model.selectMode(.personal)
        let preview = try await model.health.preview(days: 30, in: model)
        XCTAssertTrue(model.health.save(preview, automatic: false, in: model))
        XCTAssertNil(model.diary.healthLink)
        XCTAssertEqual(model.diary.entries.count, 1)
        XCTAssertFalse(model.health.save(preview, automatic: true, in: model))
        model.selectMode(.demo)
        await model.health.refresh(linkID: UUID(), in: model)
        do {
            _ = try await model.health.preview(days: 7, in: model)
            XCTFail("Demo accessed Health")
        } catch { XCTAssertTrue(error is CancellationError) }
        let authorizations = await source.accessRequests
        XCTAssertEqual(authorizations, [true])
    }

    @MainActor func testLateUpdateCannotUndoStopOrErase() async throws {
        for erase in [false, true] {
            let source = HealthTestSource()
            let model = AppModel(volatile: true, healthSync: HealthSync(source: source))
            model.selectMode(.personal)
            let preview = try await model.health.preview(days: 90, in: model)
            XCTAssertTrue(model.health.save(preview, automatic: true, in: model))
            let id = try XCTUnwrap(model.diary.healthLink?.id)
            await source.pauseNext()
            let update = Task { await model.health.refresh(linkID: id, in: model) }
            await source.waitForRead()
            if erase { XCTAssertTrue(model.libre.disconnect(in: model, eraseDiary: true)) }
            else { XCTAssertTrue(model.health.stop(in: model)) }
            await source.finish()
            await update.value
            XCTAssertNil(model.diary.healthLink)
            XCTAssertFalse(model.health.checking)
            XCTAssertEqual(model.diary.entries.count, erase ? 0 : 1)
        }
    }

    func testReplacedWorkoutDeletionAndEmptyResponseRespectLocalEdits() throws {
        let start = Date().shifted(days: -1)
        let link = HealthLink(id: UUID(), cursor: .init(start: start))
        var diary = Diary()
        diary.healthLink = link
        func page(_ id: String?, minutes: Int = 30, deleted: Set<String> = []) -> HealthChanges {
            let workout = id.map { identifier in
                HealthWorkout(id: identifier, start: start, end: start.offset(minutes: minutes),
                              name: "Strength training", source: "LIFTAG",
                              reference: .init(sampleID: identifier, identity: Data([5])))
            }
            return HealthChanges(records: .init(workouts: [workout].compactMap { $0 }, carbs: []),
                                 deleted: deleted, next: link.cursor)
        }
        diary.syncHealth(page("v1"), linkID: link.id)
        diary.syncHealth(page("v2", minutes: 45, deleted: ["v1"]), linkID: link.id)
        diary.syncHealth(page(nil), linkID: link.id)
        XCTAssertEqual(diary.entries.count, 1)
        XCTAssertEqual(diary.entry("v1")?.workoutEnd, start.offset(minutes: 45))
        var unedited = diary
        unedited.syncHealth(page(nil, deleted: ["v2"]), linkID: link.id)
        XCTAssertTrue(unedited.entries.isEmpty)
        var personal = try XCTUnwrap(diary.entry("v1")?.value)
        personal.note = "Local correction"
        diary.correct("v1", to: personal)
        diary.syncHealth(page("v3", minutes: 46, deleted: ["v2"]), linkID: link.id)
        diary.syncHealth(page(nil, deleted: ["v3"]), linkID: link.id)
        XCTAssertEqual(diary.entries.count, 1)
        XCTAssertEqual(diary.entries.first?.value, personal)
        XCTAssertEqual(diary.entries.first?.history.count, 1)
    }
}
