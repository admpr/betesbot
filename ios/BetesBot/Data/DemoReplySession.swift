import Foundation

/// A one-use invitation to propose an answer to the fictional seventh breakfast.
/// The code correlates a reply with this screen. It is not proof of the sender's identity.
struct DemoReplySession {
    let code = String(UUID().uuidString.prefix(8))
    let request: TimingRequest
    private let issuedAt: Date
    private(set) var used = false
    var expiresAt: Date { issuedAt.addingTimeInterval(600) }

    init?(diary: Diary, now: Date = .now) {
        guard diary.demoDay != nil, let pending = diary.timingRequest(for: DemoDiary.photoID) else { return nil }
        request = pending
        issuedAt = now
    }

    mutating func receive(_ url: URL, diary: Diary, now: Date = .now) -> MealTimeProposal? {
        guard !used, diary.demoDay != nil, now >= issuedAt, now < expiresAt,
              let reply = decode(url),
              let proposal = diary.proposal(for: request, reply: reply, now: now) else { return nil }
        used = true
        return proposal
    }

    private func decode(_ url: URL) -> TimingReply? {
        let raw = url.absoluteString
        // Only plain ASCII fields. Never accept a transcript, record ID or callback address.
        guard raw.utf8.count <= 100, raw.hasPrefix("betesbot://demo/breakfast?"), !raw.contains("%"),
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.fragment == nil,
              let fields = parts.queryItems, fields.count == 3,
              fields.contains(URLQueryItem(name: "v", value: "1")),
              fields.contains(URLQueryItem(name: "code", value: code)),
              let value = fields.first(where: { $0.name == "answer" })?.value else { return nil }
        if value == "unknown" { return .unknown }
        guard value.utf8.count == 4, value.utf8.allSatisfy({ (48...57).contains($0) }),
              let hour = Int(value.prefix(2)), let minute = Int(value.suffix(2)) else { return nil }
        return .clock(hour: hour, minute: minute)
    }
}
