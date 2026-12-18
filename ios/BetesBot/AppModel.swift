import SwiftUI

/// The two sections of the app. `GlassTabBar` switches between them.
enum AppTab: String {
    case diary = "Diary", assistant = "Assistant"
}

enum Page: Hashable, Identifiable {
    case calendar, settings, insights, chart, add, notes, investigation, reviews, demo, demoReply, demoAI, presentation
    case watch, range, libre, healthImport, meal(String?)
    case edit(LogKind, String?), photo, sources, match(String, String)
    case reminders, breakfastReminder, markBreakfast(String, Double), recipes, useRecipe(String)
    case check(String), checkInjection(String), prepareNote
    case record(String), timing(TimingRequest, proposal: MealTimeProposal? = nil)
    var id: Self { self }
}

@Observable @MainActor
final class AppModel {
    private(set) var diary: Diary
    private(set) var mode: DiaryMode
    let libre: LibreFeed
    let health: HealthSync
    let demoAI = DemoAgent()
    var day: Date
    var tab = AppTab.diary
    /// The quick add card over the tab bar is open.
    var quickAdd = false
    /// The text in the chat field of the bottom bar.
    var chatDraft = ""
    /// A question that the bottom bar sent. The chat answers it and clears it.
    var chatOutbox: String?
    /// The chat is waiting for an answer, so the send button is off.
    var chatBusy = false
    var entryToReveal: String?
    private var revealAfterDismissal: String?
    var modal: Page?
    var path: [Page] = []
    var message: String?
    var error: String?
    var loadFailed = false
    var conversation: [Exchange] = []
    var composing = false
    private let storage: DiaryStorage?
    private var toastTask: Task<Void, Never>?
    private var notificationTask: Task<Void, Never>?
    // A presentation never replaces either archive. Keep the return point in memory only.
    private struct Presentation {
        let mode: DiaryMode
        let diary: Diary
        let day: Date
        let liveLink: LibreLink?
    }
    private var presentation: Presentation?
    var presentingMonth: Bool { presentation != nil }
    var livePreview: Bool { presentation?.liveLink?.key != nil }
    var displayLink: LibreLink? { isDemo ? presentation?.liveLink : diary.libreLink }

    init(volatile: Bool = false, staged: Bool = false, feed: LibreFeed? = nil, healthSync: HealthSync? = nil) {
        #if DEBUG
        libre = feed ?? (volatile ? LibreFeed.fixture() : LibreFeed())
        health = healthSync ?? (volatile ? HealthSync(source: FixtureHealthSource()) : HealthSync())
        #else
        libre = feed ?? LibreFeed()
        health = healthSync ?? HealthSync()
        #endif
        let file = volatile ? nil : DiaryStorage()
        storage = file
        let savedMode = UserDefaults.standard.string(forKey: "diaryMode") ?? ""
        let chosenMode = volatile ? .demo : (DiaryMode(rawValue: savedMode) ?? .demo)
        mode = chosenMode
        do {
            let loaded = try file?.read(chosenMode) ?? DemoDiary.make(staged: staged)
            diary = loaded
            day = loaded.demoDay ?? .now
        } catch {
            diary = Diary()
            day = .now
            loadFailed = true
        }
    }

    var isDemo: Bool { mode == .demo }

    func requestNotificationAccess() async -> Bool {
        guard !isDemo, storage != nil else { return false }
        return (try? await LogNotifications.requestAccess()) == true
    }

    func open(_ route: Page) {
        if modal == nil {
            path = []
            modal = route
        } else {
            path.append(route)
        }
    }

    func openTiming(_ id: String, correction: Bool = false) {
        guard let request = diary.timingRequest(for: id, correction: correction) else { return }
        open(.timing(request))
    }

    func close() {
        modal = nil
    }

    /// Opens Insights from any sheet, in place of that sheet.
    func showInsights() {
        composing = false
        path = []
        modal = .insights
    }

    func back() {
        if path.isEmpty { close() } else { path.removeLast() }
    }

    func show(_ tab: AppTab) {
        close()
        composing = false
        self.tab = tab
    }

    func reveal(_ entry: Entry) {
        day = entry.time
        if modal == nil { entryToReveal = entry.id }
        else { revealAfterDismissal = entry.id }
        show(.diary)
    }

    func didDismissSheet() {
        path = []
        // The keyboard and sheet must finish changing the scroll view's bounds first.
        if let id = revealAfterDismissal {
            entryToReveal = id
            revealAfterDismissal = nil
        }
    }

    /// Deletes an entry that the person added, and closes its sheet.
    func delete(_ id: String) {
        guard diary.entry(id)?.canDelete == true else { return }
        if case .record(id) = modal { modal = nil }
        if change("You deleted an entry.", { $0.remove(id) }) { toast("Entry deleted") }
    }

    func toast(_ text: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) { message = text }
        toastTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2.6)) } catch { return }
            withAnimation(.easeIn(duration: 0.16)) { self?.message = nil }
        }
    }

    @discardableResult
    func change(_ reason: String? = nil, _ body: (inout Diary) -> Void) -> Bool {
        guard !loadFailed else { return false }
        var copy = diary
        body(&copy)
        guard copy != diary else { return true }
        if let watch = copy.watch, watch.status == .active {
            if let reason, watch.id == diary.watch?.id {
                copy.recordReview(after: diary.comparison, trigger: reason)
            } else if let last = diary.watch, last.status != .active,
                      last.recipeID == watch.recipeID, last.servings == watch.servings, let frozen = last.frozen {
                copy.recordReview(after: frozen, trigger: "You resumed your question.")
            }
        }
        copy.clearInvalidChecks()
        do {
            if !presentingMonth { try storage?.write(copy, mode: mode) }
            let old = diary.notificationDates
            if diary.healthLink != nil && copy.healthLink == nil { health.invalidate() }
            let refreshBot = isDemo && (demoAI.botEnabled || demoAI.sharingLibre) &&
                (diary.watch?.id != copy.watch?.id || diary.comparison != copy.comparison)
            diary = copy
            if refreshBot {
                let reading = livePreview && demoAI.sharingLibre ? SharedLibreReading(feed: libre, now: .now) : nil
                demoAI.review(copy, reading: reading)
            }
            if old != copy.notificationDates, !isDemo, storage != nil {
                let pending = copy.notificationDates
                let previous = notificationTask
                notificationTask = Task { [weak self] in
                    await previous?.value
                    do { try await LogNotifications.sync(from: old, to: pending) }
                    catch {
                        if self?.mode == .personal {
                            self?.error = "Your changes are saved. The reminder will only appear inside the diary."
                        }
                    }
                }
            }
            return true
        } catch {
            self.error = "Your changes couldn’t be saved on this iPhone. Check the available storage and try again."
            return false
        }
    }

    func selectMode(_ mode: DiaryMode) {
        guard !presentingMonth else { endPresentation(); return }
        do {
            let next = try storage?.read(mode) ?? (mode == .demo ? DemoDiary.make() : Diary())
            if storage != nil { UserDefaults.standard.set(mode.rawValue, forKey: "diaryMode") }
            libre.invalidate()
            health.invalidate()
            demoAI.disconnect()
            clearComposer()
            self.mode = mode
            conversation = []
            entryToReveal = nil
            revealAfterDismissal = nil
            diary = next
            day = next.demoDay ?? .now
            message = nil
            loadFailed = false
            show(.diary)
        } catch {
            self.error = "This diary couldn’t be opened. The saved file is unchanged."
        }
    }

    func resetDemo(staged: Bool) {
        let month = presentingMonth
        guard isDemo, change(nil, { $0 = month ? DemoDiary.month(staged: staged) : DemoDiary.make(staged: staged) }) else { return }
        conversation = []
        entryToReveal = nil
        revealAfterDismissal = nil
        day = diary.demoDay ?? .now
        show(.diary)
    }

    func presentMonth(live: Bool) {
        guard !presentingMonth, !loadFailed else { return }
        var link: LibreLink?
        if live {
            if isDemo {
                link = try? storage?.read(.personal).libreLink
            } else {
                link = diary.libreLink
            }
            guard link?.key != nil else {
                error = "Connect LibreLinkUp in the private diary first, or start with sample readings."
                return
            }
        }
        let previous = Presentation(mode: mode, diary: diary, day: day, liveLink: link)
        clearPresentationState()
        presentation = previous
        mode = .demo
        diary = DemoDiary.month()
        day = diary.demoDay ?? .now
        demoAI.review(diary)
        show(.diary)
    }

    func endPresentation() {
        guard let previous = presentation else { return }
        clearPresentationState()
        demoAI.disconnect()
        presentation = nil
        mode = previous.mode
        diary = previous.diary
        day = previous.day
        show(.diary)
    }

    private func clearPresentationState() {
        clearComposer()
        libre.invalidate()
        health.invalidate()
        conversation = []
        message = nil
        entryToReveal = nil
        revealAfterDismissal = nil
    }

    private func clearComposer() {
        quickAdd = false
        chatDraft = ""
        chatOutbox = nil
        chatBusy = false
        composing = false
    }
}
