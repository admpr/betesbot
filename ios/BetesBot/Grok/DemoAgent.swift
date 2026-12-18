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

    private(set) var client: GrokClient?
    private(set) var session = UUID()
    private(set) var chatEnabled = false
    private(set) var botEnabled = false
    private(set) var state = ReviewState.idle
    private(set) var host = ""
    private var reviewID: UUID?
    private var task: Task<Void, Never>?

    var summary: String {
        let chat = chatEnabled ? "Grok chat" : "Local chat"
        return botEnabled ? chat + " · " + state.label : chat
    }

    func connect(_ client: GrokClient, host: String, diary: Diary, status: GrokClient.Status) {
        guard diary.demoDay != nil else { return }
        disconnect()
        self.client = client
        self.host = host
        chatEnabled = status.provider == "grok"
        botEnabled = status.bot
        review(diary)
    }

    func disconnect() {
        cancelReview()
        client = nil
        host = ""
        chatEnabled = false
        botEnabled = false
        session = UUID()
    }

    private func cancelReview() {
        task?.cancel()
        task = nil
        if let client, let id = reviewID {
            Task { try? await client.cancelReview(id: id) }
        }
        reviewID = nil
        state = .idle
    }

    func review(_ diary: Diary) {
        cancelReview()
        guard botEnabled, let client, diary.watch?.status == .active,
              let snapshot = GrokSnapshot(diary: diary) else { return }
        let id = UUID()
        reviewID = id
        state = .pending
        task = Task { [weak self] in
            do {
                var response = try await client.startReview(id: id, snapshot: snapshot)
                for _ in 0..<40 where response.status == "pending" {
                    try await Task.sleep(for: .seconds(2))
                    response = try await client.review(id: id)
                }
                guard self?.reviewID == id, !Task.isCancelled else { return }
                guard response.provider == "grok-bot", response.status == "complete",
                      let decision = response.decision.flatMap(ReviewState.init(rawValue:)),
                      decision == .wait || decision == (snapshot.pending ? .ask : .update) else {
                    throw GrokClientError.invalidResponse
                }
                self?.state = decision
            } catch {
                guard self?.reviewID == id, !Task.isCancelled else { return }
                self?.state = .unavailable
            }
            self?.reviewID = nil
            try? await client.cancelReview(id: id)
        }
    }
}

extension GrokReply {
    func answer(in diary: Diary) throws -> DiaryAnswer {
        guard diary.demoDay != nil, provider == "grok", !reply.trimmed.isEmpty, reply.count <= 1200 else {
            throw GrokClientError.invalidResponse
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
        default: throw GrokClientError.invalidResponse
        }
        guard !tools.isEmpty else { throw GrokClientError.invalidResponse }
        var answer = diary.answer(for: intent)
        answer.text = reply
        return answer
    }
}
