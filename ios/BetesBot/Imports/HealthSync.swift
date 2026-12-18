import Foundation
import Observation

struct HealthPreview {
    let changes: HealthChanges
    fileprivate let generation: UUID
}

/// Setup and authorization happen only from the user's review screen. Each
/// foreground visit makes one read, independently of the Libre polling task.
@Observable @MainActor
final class HealthSync {
    @ObservationIgnored private let source: any HealthSource
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var request = UUID()
    private(set) var checking = false
    private(set) var lastCheck: Date?
    private(set) var failed = false
    private(set) var refreshID = 0

    init(source: any HealthSource = AppleHealthReader()) {
        self.source = source
    }

    var available: Bool { source.available }

    func pause() {
        request = UUID()
        checking = false
    }

    func invalidate() {
        generation = UUID()
        pause()
        lastCheck = nil
        failed = false
    }

    func preview(days: Int, in model: AppModel) async throws -> HealthPreview {
        guard !model.isDemo, !model.loadFailed, !Task.isCancelled,
              model.diary.healthLink == nil else { throw CancellationError() }
        let run = generation
        let now = Date()
        let start = Calendar.current.startOfDay(for: now).shifted(days: 1 - days)
        let page = try await source.changes(since: HealthCursor(start: start), until: now, authorize: true)
        guard generation == run, !model.isDemo, !model.loadFailed, !Task.isCancelled,
              model.diary.healthLink == nil else { throw CancellationError() }
        return HealthPreview(changes: page, generation: run)
    }

    @discardableResult
    func save(_ preview: HealthPreview, automatic: Bool, in model: AppModel) -> Bool {
        guard preview.generation == generation, !model.isDemo, !model.loadFailed,
              model.diary.healthLink == nil else { return false }
        let page = preview.changes
        let saved = model.change("You connected Apple Health records.") { diary in
            if automatic {
                let id = UUID()
                diary.healthLink = HealthLink(id: id, cursor: page.next)
                diary.syncHealth(page, linkID: id)
            } else {
                diary.apply(page.batch)
            }
        }
        guard saved else { return false }
        invalidate()
        if automatic { lastCheck = .now }
        return true
    }

    @discardableResult
    func stop(in model: AppModel) -> Bool {
        guard !model.isDemo, model.diary.healthLink != nil else { return false }
        return model.change(nil) { $0.healthLink = nil }
    }

    func requestRefresh() {
        if !checking { refreshID &+= 1 }
    }

    func refresh(linkID: UUID, in model: AppModel) async {
        guard !model.isDemo, !model.loadFailed, !Task.isCancelled,
              let link = model.diary.healthLink, link.id == linkID else { return }
        let run = UUID()
        request = run
        checking = true
        defer { if request == run { checking = false } }
        func canApply() -> Bool {
            !Task.isCancelled && request == run && !model.isDemo && !model.loadFailed
                && model.diary.healthLink == link
        }
        do {
            let page = try await source.changes(since: link.cursor, until: .now, authorize: false)
            guard canApply(), page.next.start == link.cursor.start else { return }
            guard model.change("Apple Health updated your diary.", { $0.syncHealth(page, linkID: linkID) }) else {
                failed = true
                return
            }
            lastCheck = .now
            failed = false
        } catch {
            if canApply() { failed = true }
        }
    }
}

#if DEBUG
/// UI automation always stays in memory. It never prompts for Health access.
struct FixtureHealthSource: HealthSource {
    let available = true

    func changes(since cursor: HealthCursor, until end: Date, authorize: Bool) async throws -> HealthChanges {
        var next = cursor
        next.workouts = Data([1])
        next.carbs = Data([1])
        let first = cursor.workouts == nil && !ProcessInfo.processInfo.arguments.contains("-empty-health")
        let start = Calendar.current.startOfDay(for: end)
        let records = HealthImport(
            workouts: first ? [.init(id: "sample-lift", start: start.at(8), end: start.at(9),
                                     name: "Strength training", source: "LIFTAG")] : [],
            carbs: first ? [.init(id: "sample-meal", time: start.at(10), grams: 43, source: "Kalorické Tabuľky", isDailyTotal: false),
                            .init(id: "sample-day", time: start.shifted(days: -1), grams: 185, source: "Kalorické Tabuľky", isDailyTotal: true)] : []
        )
        return HealthChanges(records: records, next: next)
    }
}
#endif
