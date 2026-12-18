import Foundation
import Observation

@MainActor @Observable
final class DemoAgent {
    enum ReviewState: String {
        case idle, pending, ask, wait, update, unavailable

        var label: String {
            switch self {
            case .idle: "Ready"
            case .pending: "Reviewing…"
            case .ask: "Asked about breakfast"
            case .wait: "Waiting for records"
            case .update: "Reviewed"
            case .unavailable: "Unavailable"
            }
        }
    }

    private(set) var client: DemoAIClient?
    private(set) var session = UUID()
    private(set) var provider = "local"
    var chatEnabled: Bool { provider != "local" }
    var chatName: String { provider == "openai" ? "OpenAI" : provider == "grok" ? "Grok" : "Local" }
    private(set) var botEnabled = false
    private(set) var sharingLibre = false
    private(set) var invitation: String?
    private(set) var state = ReviewState.idle
    private(set) var host = ""
    private var reviewID: UUID?
    private var task: Task<Void, Never>?

    var summary: String {
        let chat = chatName + " chat"
        return botEnabled ? chat + " · " + state.label : chat
    }

    func connect(_ client: DemoAIClient, host: String, diary: Diary, status: DemoAIClient.Status) {
        guard diary.demoDay != nil else { return }
        disconnect()
        self.client = client
        self.host = host
        provider = status.provider
        botEnabled = status.bot
        review(diary)
    }

    func disconnect() {
        sharingLibre = false
        cancelReview()
        client = nil
        host = ""
        provider = "local"
        botEnabled = false
        session = UUID()
    }

    private func cancelReview() {
        invitation = nil
        task?.cancel()
        task = nil
        if let client, let id = reviewID {
            Task { try? await client.cancelReview(id: id) }
        }
        reviewID = nil
        state = .idle
    }

    func stopSharing() {
        guard sharingLibre else { return }
        sharingLibre = false
        cancelReview()
    }

    func shareLatest(in model: AppModel) {
        guard model.livePreview, client != nil, model.diary.watch?.status == .active,
              let reading = SharedLibreReading(feed: model.libre, now: .now) else {
            model.error = "Wait for a fresh Libre reading and check that the breakfast comparison is active."
            return
        }
        sharingLibre = true
        review(model.diary, reading: reading, manual: !botEnabled)
    }

    func review(_ diary: Diary, reading: SharedLibreReading? = nil, manual: Bool = false) {
        cancelReview()
        guard botEnabled || (manual && sharingLibre && reading != nil),
              let client, diary.watch?.status == .active,
              let snapshot = DemoAISnapshot(diary: diary) else {
            sharingLibre = false
            return
        }
        let live = sharingLibre ? reading : nil
        let id = UUID()
        reviewID = id
        state = .pending
        task = Task { [weak self] in
            do {
                try Task.checkCancellation()
                var response = try await client.startReview(id: id, snapshot: snapshot, liveGlucose: live, manual: manual)
                guard self?.reviewID == id, !Task.isCancelled else { return }
                if manual {
                    self?.invitation = "Use BetesBot MCP get_breakfast_comparison with reviewId \(id.uuidString). Confirm whether liveGlucose is present, keeping the value private. Use only the fictional snapshot for submit_review with that ID. Choose ask if snapshot.pending is true, otherwise update. No medical advice or forwarding."
                }
                for _ in 0..<(manual ? 140 : 40) {
                    if response.status != "pending" { break }
                    try await Task.sleep(for: .seconds(2))
                    response = try await client.review(id: id)
                }
                guard self?.reviewID == id, !Task.isCancelled else { return }
                guard response.provider == "grok-bot", response.status == "complete",
                      let decision = response.decision.flatMap(ReviewState.init(rawValue:)),
                      decision == .wait || decision == (snapshot.pending ? .ask : .update) else {
                    throw DemoAIClientError.invalidResponse
                }
                self?.state = decision
            } catch {
                guard self?.reviewID == id, !Task.isCancelled else { return }
                self?.state = .unavailable
            }
            self?.invitation = nil
            if manual { self?.sharingLibre = false }
            self?.reviewID = nil
            try? await client.cancelReview(id: id)
        }
    }
}

extension DemoAIReply {
    func answer(in diary: Diary) throws -> DiaryAnswer {
        guard diary.demoDay != nil, ["grok", "openai"].contains(provider),
              !reply.trimmed.isEmpty, reply.count <= 1200 else {
            throw DemoAIClientError.invalidResponse
        }
        // Only attach evidence and destinations that the local diary can construct.
        let intent: AssistantIntent
        switch action {
        case "none": return DiaryAnswer(reply)
        case "reviewEntries": intent = .reviewEntries
        case "breakfastToday": intent = .breakfastToday
        case "breakfastYesterday": intent = .breakfastYesterday
        case "compareBreakfasts": intent = .compareBreakfasts
        case "explainComparison": intent = .explainComparison
        case "showException": intent = .showException
        case "prepareVisitNote": intent = .prepareVisitNote
        default: throw DemoAIClientError.invalidResponse
        }
        guard !tools.isEmpty else { throw DemoAIClientError.invalidResponse }
        var answer = diary.answer(for: intent)
        answer.text = reply
        return answer
    }
}
