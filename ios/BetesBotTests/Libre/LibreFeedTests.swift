import XCTest
@testable import BetesBot

private actor TestService: LibreService {
    let date: Date
    var people = [LibreConnection(id: "first", name: "One"), LibreConnection(id: "second", name: "Two")]
    var problem: LibreClientError?
    private(set) var requests = [String]()
    private var gate: CheckedContinuation<Void, Never>?
    private var waitForNext = false
    private var start: CheckedContinuation<Void, Never>?

    init(date: Date) { self.date = date }
    func fail(with problem: LibreClientError?) { self.problem = problem }
    func pauseNextRequest() { waitForNext = true }
    func waitUntilPaused() async {
        if gate == nil { await withCheckedContinuation { start = $0 } }
    }
    func resume() { gate?.resume(); gate = nil }

    func signIn(email: String, password: String) throws -> LibreSession {
        requests.append("signIn")
        return try LibreSession.fake(expiresAt: date.addingTimeInterval(3600))
    }
    func connections(session: LibreSession) -> [LibreConnection] {
        requests.append("profiles")
        return people
    }
    func glucose(session: LibreSession, patientID: String) async throws -> LibreSnapshot {
        requests.append(patientID)
        if waitForNext {
            waitForNext = false
            await withCheckedContinuation {
                gate = $0
                start?.resume()
                start = nil
            }
        }
        if let problem { throw problem }
        return LibreSnapshot(latest: .init(time: date, mmol: 6.1, trend: 3), history: [])
    }
}

private actor TestVault: LibreVault {
    var items = [UUID: LibreAuthorization]()
    var reject = false
    func denyStorage() { reject = true }
    func store(_ access: LibreAuthorization, for key: UUID) throws {
        if reject { throw LibreIssue.keychain }
        items[key] = access
    }
    func read(_ key: UUID) -> LibreAuthorization? { items[key] }
    func delete(_ key: UUID) { items[key] = nil }
}

@MainActor
private final class FeedContext {
    let service: TestService
    let vault = TestVault()
    let model: AppModel
    let now = Date(timeIntervalSince1970: 1_798_900_000)
    var feed: LibreFeed { model.libre }
    private let time: TestTime
    private final class TestTime { var date: Date; init(_ date: Date) { self.date = date } }

    init() {
        let clock = TestTime(now)
        time = clock
        service = TestService(date: now)
        let feed = LibreFeed(service: service, vault: vault, now: { clock.date })
        model = AppModel(volatile: true, feed: feed)
        model.selectMode(.personal)
    }

    func advance(_ offset: Double) { time.date = now.addingTimeInterval(offset) }
    func signIn() async throws -> LibreProfiles {
        try await feed.signIn(email: "test@example.invalid", password: "example", in: model)
    }
    func connect() async throws {
        let profiles = try await signIn()
        try await feed.connect(profiles, id: "first", in: model)
    }
}

final class LibreFeedTests: XCTestCase {
    @MainActor func testPresentationNeverMergesLiveGlucoseWithSyntheticHistory() async throws {
        let c = FeedContext()
        try await c.connect()
        let original = c.model.diary
        c.model.presentMonth(live: true)
        XCTAssertTrue(c.model.livePreview)
        XCTAssertTrue(c.model.isDemo)
        let snapshot = try XCTUnwrap(DemoAISnapshot(diary: c.model.diary))
        XCTAssertEqual(snapshot.month?.injectionLogs, 60)
        XCTAssertEqual(snapshot.month?.meals, 110)
        XCTAssertGreaterThan(snapshot.month?.workouts ?? 0, 6)
        await c.feed.refresh(in: c.model)
        XCTAssertFalse(c.feed.previewTrace.isEmpty)
        XCTAssertNil(c.model.diary.libreLink)
        XCTAssertFalse(c.model.diary.sensor.contains { $0.source == .libreLinkUp })
        XCTAssertEqual(snapshot, DemoAISnapshot(diary: c.model.diary))
        c.model.change { $0.notes = "Fictional" }
        c.model.endPresentation()
        XCTAssertTrue(c.feed.previewTrace.isEmpty)
        XCTAssertFalse(c.model.isDemo)
        XCTAssertEqual(original, c.model.diary)
    }

    @MainActor func testLatePreviewResponseCannotReachRestoredDiary() async throws {
        let c = FeedContext()
        try await c.connect()
        let original = c.model.diary
        c.model.presentMonth(live: true)
        await c.service.pauseNextRequest()
        let pending = Task { await c.feed.refresh(in: c.model) }
        await c.service.waitUntilPaused()
        c.model.endPresentation()
        await c.service.resume()
        await pending.value
        XCTAssertTrue(c.feed.previewTrace.isEmpty)
        XCTAssertNil(c.feed.current)
        XCTAssertEqual(original, c.model.diary)
    }

    func testMonthFillsCalendarDaysAndPreservesBreakfastEvidence() throws {
        let diary = DemoDiary.month()
        let day = try XCTUnwrap(diary.demoDay)
        XCTAssertEqual(diary.comparison, DemoDiary.make(day: day).comparison)
        XCTAssertEqual(Set(diary.sensor.map(\.time)).count, diary.sensor.count)
        XCTAssertEqual(Set(diary.entries.map(\.id)).count, diary.entries.count)
        for i in 1...30 {
            let date = day.shifted(days: -i)
            let entries = diary.entries(on: date)
            XCTAssertGreaterThanOrEqual(entries.filter { $0.meal != nil }.count, 3)
            XCTAssertTrue(entries.contains { if case .injection = $0.details { return true }; return false })
            let period = try XCTUnwrap(Calendar.current.dateInterval(of: .day, for: date))
            XCTAssertEqual(diary.readings(on: date).count, Int(period.duration / 300))
        }
    }

    @MainActor func testSignInAloneNeverAddsRecordsOrPersistsAccess() async throws {
        let c = FeedContext()
        let profiles = try await c.signIn()
        XCTAssertEqual(profiles.people.map(\.name), ["One", "Two"])
        XCTAssertNil(c.model.diary.linkedKey)
        XCTAssertTrue(c.model.diary.sensor.isEmpty)
        let items = await c.vault.items
        XCTAssertTrue(items.isEmpty)
        do {
            try await c.feed.connect(profiles, id: "unknown", in: c.model)
            XCTFail("Unlisted profile connected")
        } catch { XCTAssertEqual(error as? LibreClientError, .noAccess) }
        let requests = await c.service.requests
        XCTAssertEqual(requests, ["signIn", "profiles"])
    }

    @MainActor func testPersonalSessionIsProtectedAndDoesNotLeakIntoTheDiary() async throws {
        let c = FeedContext()
        try await c.connect()
        let diary = c.model.diary
        XCTAssertEqual(diary.entries.count, 0)
        XCTAssertEqual(diary.sensor.count, 1)
        XCTAssertEqual(diary.sensor.first?.time, c.now)
        let session = try XCTUnwrap(diary.linkedKey)
        let stored = await c.vault.read(session)
        XCTAssertEqual(stored?.patientID, "first")
        let json = String(decoding: try JSONEncoder().encode(diary), as: UTF8.self)
        for value in ["first", "synthetic-ticket", "test@example.invalid", "example", "One", "Two"] {
            XCTAssertFalse(json.contains("\"\(value)\""))
        }
        XCTAssertEqual(c.feed.nextCheck, c.now.addingTimeInterval(60))
        await c.feed.refresh(in: c.model)
        XCTAssertEqual(diary, c.model.diary)
    }

    @MainActor func testLastReadingNeverPretendsToBeLive() async throws {
        let c = FeedContext()
        try await c.connect()
        let sample = try XCTUnwrap(c.model.diary.sensor.last)
        func display(_ seconds: TimeInterval, linked: Bool = true, conflict: Bool = false) -> LibrePresentation {
            LibrePresentation(sample, feed: c.feed, now: c.now.addingTimeInterval(seconds), connected: linked, conflict: conflict)
        }
        XCTAssertEqual(display(0).trend, .steady)
        XCTAssertTrue(display(299).fresh)
        XCTAssertNil(display(300).trend)
        XCTAssertNil(display(-1).trend)
        XCTAssertNil(display(10, linked: false).trend)
        XCTAssertNil(display(10, conflict: true).trend)
        c.advance(600)
        await c.feed.refresh(in: c.model)
        XCTAssertFalse(display(600).fresh)
        XCTAssertEqual(c.feed.lastCheck, c.now.addingTimeInterval(600))
    }

    @MainActor func testNewProfileCannotBeGraftedOntoSavedHistory() async throws {
        let c = FeedContext()
        try await c.connect()
        XCTAssertTrue(c.feed.disconnect(in: c.model))
        XCTAssertNil(c.feed.current)
        XCTAssertNil(c.model.diary.linkedKey)
        let profiles = try await c.signIn()
        do {
            try await c.feed.connect(profiles, id: "second", in: c.model)
            XCTFail("Changed patient")
        } catch { XCTAssertEqual(error as? LibreIssue, .wrongProfile) }
        XCTAssertEqual(c.model.diary.sensor.count, 1)
        let requests = await c.service.requests
        XCTAssertFalse(requests.contains("second"))
        try await c.feed.connect(profiles, id: "first", in: c.model)
        XCTAssertNotNil(c.model.diary.linkedKey)
        XCTAssertEqual(c.model.diary.sensor.count, 1)
    }

    @MainActor func testKeychainFailureRollsBackFirstConnection() async throws {
        let c = FeedContext()
        await c.vault.denyStorage()
        do {
            try await c.connect()
            XCTFail("Connected with no secure storage")
        } catch { XCTAssertEqual(error as? LibreIssue, .keychain) }
        XCTAssertEqual(c.model.diary, Diary())
        XCTAssertNil(c.feed.current)
    }

    @MainActor func testCancellationAndLeavingPrivateDiaryInvalidateSetup() async throws {
        let c = FeedContext()
        let profiles = try await c.signIn()
        c.model.selectMode(.demo)
        let before = c.model.diary
        do {
            _ = try await c.signIn()
            XCTFail("Signed in from demo mode")
        } catch { XCTAssertTrue(error is CancellationError) }
        await c.feed.refresh(in: c.model)
        XCTAssertEqual(c.model.diary, before)
        c.model.selectMode(.personal)
        do {
            try await c.feed.connect(profiles, id: "first", in: c.model)
            XCTFail("Reused an old setup")
        } catch { XCTAssertTrue(error is CancellationError) }
        let requests = await c.service.requests
        XCTAssertEqual(requests, ["signIn", "profiles"])
    }

    @MainActor func testLateResponseCannotRepopulateErasedDiary() async throws {
        let c = FeedContext()
        try await c.connect()
        let oldKey = try XCTUnwrap(c.model.diary.linkedKey)
        await c.service.pauseNextRequest()
        let request = Task { await c.feed.refresh(in: c.model) }
        await c.service.waitUntilPaused()
        XCTAssertTrue(c.feed.disconnect(in: c.model, eraseDiary: true))
        await c.service.resume()
        await request.value
        XCTAssertEqual(c.model.diary, Diary())
        XCTAssertNil(c.feed.current)
        XCTAssertFalse(c.feed.refreshing)
        let stored = await c.vault.read(oldKey)
        XCTAssertNil(stored)
    }

    @MainActor func testUnlockCanRefreshWhileCancelledRequestFinishes() async throws {
        let c = FeedContext()
        try await c.connect()
        await c.service.pauseNextRequest()
        let old = Task { await c.feed.refresh(in: c.model) }
        await c.service.waitUntilPaused()
        c.feed.pause()
        XCTAssertFalse(c.feed.refreshing)
        c.advance(90)
        await c.feed.refresh(in: c.model)
        XCTAssertEqual(c.feed.lastCheck, c.now.addingTimeInterval(90))
        await c.service.fail(with: .offline)
        await c.service.resume()
        await old.value
        XCTAssertNil(c.feed.issue)
        XCTAssertNotNil(c.feed.current)
        XCTAssertEqual(c.feed.nextCheck, c.now.addingTimeInterval(150))
    }

    @MainActor func testForegroundLoopRestartsFromTheSecureSessionAndHonorsCancellation() async throws {
        let c = FeedContext()
        try await c.connect()
        let key = try XCTUnwrap(c.model.diary.linkedKey)
        c.feed.invalidate()
        c.advance(10)
        await c.service.pauseNextRequest()
        let running = Task { await c.feed.follow(key: key, in: c.model) }
        await c.service.waitUntilPaused()
        running.cancel()
        await c.service.resume()
        await running.value
        XCTAssertNil(c.feed.lastCheck)
        XCTAssertFalse(c.feed.refreshing)
        await c.feed.refresh(in: c.model)
        XCTAssertEqual(c.feed.lastCheck, c.now.addingTimeInterval(10))
        XCTAssertEqual(c.model.diary.sensor.count, 1)
        XCTAssertTrue(c.feed.isFresh(try XCTUnwrap(c.model.diary.sensor.first), at: c.now.addingTimeInterval(15)))
        let calls = await c.service.requests
        XCTAssertEqual(calls, ["signIn", "profiles", "first", "first", "first"])
    }

    @MainActor func testExpiredSessionStopsUntilNewSignIn() async throws {
        let c = FeedContext()
        try await c.connect()
        c.advance(3600)
        await c.feed.refresh(in: c.model)
        XCTAssertEqual(c.feed.issue, .service(.expired))
        XCTAssertNil(c.feed.nextCheck)
        XCTAssertNil(c.feed.current)
        XCTAssertEqual(c.model.diary.sensor.count, 1)
        let calls = await c.service.requests
        XCTAssertEqual(calls, ["signIn", "profiles", "first"])
    }

    @MainActor func testRateLimitAndOfflineBackoffNeverRefreshTheReadingTime() async throws {
        let c = FeedContext()
        try await c.connect()
        await c.service.fail(with: .rateLimited)
        c.advance(60)
        await c.feed.refresh(in: c.model)
        XCTAssertEqual(c.feed.nextCheck, c.now.addingTimeInterval(960))
        XCTAssertNil(c.feed.current)
        c.feed.requestRefresh()
        await c.feed.refresh(in: c.model)
        let calls = await c.service.requests
        XCTAssertEqual(calls.count, 4)
        await c.service.fail(with: .offline)
        c.advance(960)
        await c.feed.refresh(in: c.model)
        XCTAssertEqual(c.feed.nextCheck, c.now.addingTimeInterval(1020))
        c.advance(1020)
        await c.feed.refresh(in: c.model)
        XCTAssertEqual(c.feed.nextCheck, c.now.addingTimeInterval(1140))
        XCTAssertEqual(c.feed.lastCheck, c.now)
        await c.service.fail(with: nil)
        c.advance(1140)
        await c.feed.refresh(in: c.model)
        XCTAssertNil(c.feed.issue)
        XCTAssertEqual(c.feed.nextCheck, c.now.addingTimeInterval(1200))
        XCTAssertEqual(c.model.diary.sensor.count, 1)
        XCTAssertEqual(c.feed.current?.time, c.now)
    }

    #if targetEnvironment(simulator)
    func testIsolatedKeychainRoundTripAndRemoval() async throws {
        let key = UUID()
        let item = LibreAuthorization(session: try .fake(expiresAt: Date(timeIntervalSince1970: 1_999_999_999)),
                                      patientID: "test-only")
        let vault = LibreKeychain()
        try await vault.store(item, for: key)
        let read = try await vault.read(key)
        XCTAssertEqual(read, item)
        try await vault.delete(key)
        let removed = try await vault.read(key)
        XCTAssertNil(removed)
        try await vault.delete(key)
    }
    #endif
}
