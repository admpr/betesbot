import Foundation
import Observation

protocol LibreService: Sendable {
    func signIn(email: String, password: String) async throws -> LibreSession
    func connections(session: LibreSession) async throws -> [LibreConnection]
    func glucose(session: LibreSession, patientID: String) async throws -> LibreSnapshot
}

extension LibreClient: LibreService {}

struct LibreProfiles {
    fileprivate let session: LibreSession
    fileprivate let attempt: UUID
    let people: [LibreConnection]
}

enum LibreIssue: Error, Equatable {
    case service(LibreClientError)
    case noProfiles, wrongProfile, keychain, save

    init(_ error: Error) {
        if let issue = error as? LibreIssue { self = issue }
        else if let problem = error as? LibreClientError { self = .service(problem) }
        else { self = .service(.unavailable) }
    }

    var explanation: String {
        switch self {
        case .noProfiles: "No shared profiles. Accept your invitation in LibreLinkUp, then try again."
        case .wrongProfile: "This diary already has readings from a different profile. Choose the same person to keep their history separate."
        case .keychain: "Unlock your iPhone and try again. The saved sign-in couldn’t be accessed."
        case .save: "Couldn’t save readings on this iPhone. Check available storage."
        case .service(.credentials): "Check your LibreLinkUp email and password. Use the account that received the invitation."
        case .service(.expired): "Your session ended. Sign in again to resume."
        case .service(.consentRequired): "Open LibreLinkUp to finish verifying your account or review Abbott’s terms. Then try again."
        case .service(.rateLimited): "Abbott asked us to wait. Try again in 15 minutes."
        case .service(.offline): "No internet connection. Check your connection and try again."
        case .service(.noAccess): "Sharing is unavailable for this profile. Check your invitation in LibreLinkUp."
        case .service(.updateRequired): "This connection needs an update. Use LibreLinkUp to see your readings."
        case .service(.invalidResponse): "Couldn’t verify these readings. Check the time and values in LibreLinkUp."
        case .service(.unavailable): "Can’t reach LibreLinkUp right now. Try again later."
        }
    }

    var shouldSignInAgain: Bool {
        switch self {
        case .service(.credentials), .service(.expired), .service(.noAccess): true
        default: false
        }
    }
}

@Observable @MainActor
final class LibreFeed {
    @ObservationIgnored private let service: any LibreService
    @ObservationIgnored private let vault: any LibreVault
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var attempt = UUID()
    @ObservationIgnored private var fetchID = UUID()
    @ObservationIgnored private var failures = 0

    private(set) var current: LibreSample?
    private(set) var previewTrace: [Reading] = []
    private(set) var lastCheck: Date?
    private(set) var issue: LibreIssue?
    private(set) var refreshing = false
    private(set) var nextCheck: Date?
    private(set) var refreshID = 0

    init(service: any LibreService = LibreClient(), vault: any LibreVault = LibreKeychain(),
         now: @escaping () -> Date = { .now }) {
        self.service = service
        self.vault = vault
        self.now = now
    }

    // Only the foreground task and a user-confirmed setup can fetch readings.
    // Invalidate every outstanding response before changing diaries or signing out.
    func invalidate() {
        attempt = UUID()
        pause()
        current = nil
        previewTrace = []
        lastCheck = nil
        issue = nil
        failures = 0
        nextCheck = nil
    }

    func pause() {
        // A cancelled network operation may finish after a quick unlock. The
        // previous request must neither append data nor block its replacement.
        fetchID = UUID()
        refreshing = false
    }

    private func check(_ run: UUID, _ model: AppModel) throws {
        guard !Task.isCancelled, run == attempt, !model.isDemo, !model.loadFailed else {
            throw CancellationError()
        }
    }

    func signIn(email: String, password: String, in model: AppModel) async throws -> LibreProfiles {
        let run = attempt
        try check(run, model)
        let session = try await service.signIn(email: email.trimmed, password: password)
        try check(run, model)
        guard session.expiresAt > now() else { throw LibreClientError.expired }
        let people = try await service.connections(session: session)
        try check(run, model)
        guard !people.isEmpty else { throw LibreIssue.noProfiles }
        guard Set(people.map(\.id)).count == people.count,
              people.allSatisfy({ !$0.id.trimmed.isEmpty }) else { throw LibreClientError.invalidResponse }
        return LibreProfiles(session: session, attempt: run, people: people)
    }

    func connect(_ profiles: LibreProfiles, id: String, in model: AppModel) async throws {
        let run = profiles.attempt
        try check(run, model)
        guard profiles.people.contains(where: { $0.id == id }) else { throw LibreClientError.noAccess }
        guard model.diary.libreLink?.matches(id) != false else { throw LibreIssue.wrongProfile }
        guard profiles.session.expiresAt > now() else { throw LibreClientError.expired }
        let previous = model.diary.linkedKey
        let result = try await service.glucose(session: profiles.session, patientID: id)
        try check(run, model)
        let batch = try LibreReadings(result, now: now())
        let key = UUID()
        let access = LibreAuthorization(session: profiles.session, patientID: id)
        do { try await vault.store(access, for: key) } catch { throw LibreIssue.keychain }
        do {
            try check(run, model)
            guard previous == model.diary.linkedKey else { throw CancellationError() }
            guard model.change("New LibreLinkUp readings arrived.", {
                $0.libreLink = LibreLink(patientID: id, key: key)
                $0.accept(batch, key: key)
            }) else { throw LibreIssue.save }
        } catch {
            try? await vault.delete(key)
            throw error
        }
        invalidate()
        record(batch)
        model.day = now()
        model.show(.diary)
        if let previous { removeKey(previous, in: model) }
    }

    /// The persisted reference is deactivated first. A late response can never
    /// repopulate an erased diary, even if the request ignores cancellation.
    @discardableResult
    func disconnect(in model: AppModel, eraseDiary: Bool = false) -> Bool {
        guard !model.isDemo, !model.loadFailed else { return false }
        let key = model.diary.linkedKey
        guard model.change(nil, { diary in
            if eraseDiary { diary = Diary() } else { diary.unlinkLibre() }
        }) else { return false }
        invalidate()
        if let key { removeKey(key, in: model) }
        return true
    }

    private func removeKey(_ key: UUID, in model: AppModel) {
        Task { [weak model, vault] in
            do { try await vault.delete(key) }
            catch {
                if let model, !model.isDemo {
                    model.error = "Updates stopped, but iOS couldn’t delete the old sign-in from Keychain."
                }
            }
        }
    }

    func requestRefresh() {
        guard !refreshing else { return }
        if issue == .service(.rateLimited), let nextCheck, now() < nextCheck { return }
        nextCheck = now()
        refreshID &+= 1
    }

    /// Only private mode or a separately authorized, temporary live display can supply this key.
    func follow(key: UUID, in model: AppModel) async {
        let run = attempt
        while !Task.isCancelled, run == attempt, model.displayLink?.key == key {
            if let date = nextCheck {
                let wait = date.timeIntervalSince(now())
                if wait > 0 {
                    do { try await Task.sleep(for: .seconds(min(wait, 900))) } catch { return }
                    continue
                }
            } else if issue != nil { return }
            await refresh(in: model)
            if refreshing || model.loadFailed { return }
        }
    }

    func refresh(in model: AppModel) async {
        guard !model.loadFailed, !refreshing, let link = model.displayLink,
              let key = link.key, !Task.isCancelled else { return }
        if issue == .service(.rateLimited), let nextCheck, now() < nextCheck { return }
        let run = attempt
        let fetch = UUID()
        fetchID = fetch
        refreshing = true
        defer { if fetchID == fetch { refreshing = false } }
        do {
            let item: LibreAuthorization?
            do { item = try await vault.read(key) } catch { throw LibreIssue.keychain }
            guard run == attempt, fetchID == fetch, !Task.isCancelled,
                  model.displayLink == link, !model.loadFailed else { return }
            guard let item, item.session.expiresAt > now() else { throw LibreClientError.expired }
            guard link.matches(item.patientID) else { throw LibreIssue.wrongProfile }
            let result = try await service.glucose(session: item.session, patientID: item.patientID)
            guard run == attempt, fetchID == fetch, !Task.isCancelled,
                  model.displayLink == link, !model.loadFailed else { return }
            let batch = try LibreReadings(result, now: now())
            if model.livePreview {
                // This display buffer is never attached to a Diary, model payload or saved file.
                previewTrace = batch.samples
            } else if model.isDemo || !model.change("New LibreLinkUp readings arrived.", { $0.accept(batch, key: key) }) {
                throw LibreIssue.save
            }
            record(batch)
        } catch {
            guard run == attempt, fetchID == fetch, !Task.isCancelled,
                  model.displayLink == link else { return }
            current = nil
            let problem = LibreIssue(error)
            issue = problem
            switch problem {
            case .service(.offline), .service(.unavailable):
                failures = min(failures + 1, 5)
                nextCheck = now().addingTimeInterval(min(60 * pow(2, Double(failures - 1)), 900))
            case .service(.rateLimited):
                nextCheck = now().addingTimeInterval(900)
            default:
                // No retries for credentials, permissions, storage or protocol errors.
                nextCheck = nil
            }
        }
    }

    private func record(_ readings: LibreReadings) {
        let received = now()
        current = readings.current
        issue = nil
        failures = 0
        lastCheck = received
        nextCheck = received.addingTimeInterval(60)
    }

    func isFresh(_ reading: Reading, at date: Date) -> Bool {
        guard reading.source == .libreLinkUp, let current, issue == nil,
              reading.time == current.time, reading.mmol == current.mmol,
              let lastCheck, (0..<300).contains(date.timeIntervalSince(lastCheck)) else { return false }
        return (0..<300).contains(date.timeIntervalSince(reading.time))
    }
}
