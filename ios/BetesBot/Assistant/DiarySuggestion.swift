import Foundation

enum DiarySuggestion: String, Identifiable {
    case yesterday, compare, evidence, exception, visit, today, month

    var id: String { rawValue }
    var shortLabel: String {
        switch self {
        case .yesterday: "Yesterday’s breakfast"
        case .compare: "Follow breakfasts"
        case .evidence: "What counted?"
        case .exception: "Find an exception"
        case .visit: "Draft a visit note"
        case .today: "Today’s diary"
        case .month: "Last 30 days"
        }
    }

    var question: String {
        switch self {
        case .yesterday: "What happened after breakfast yesterday?"
        case .compare: "Keep checking my gym breakfasts"
        case .evidence: "Which mornings counted?"
        case .exception: "Show me a morning that doesn’t fit"
        case .visit: "Draft a visit note"
        case .today: "Show today’s diary"
        case .month: "Summarize my last 30 days of meals and workouts"
        }
    }

    var symbol: String {
        switch self {
        case .yesterday: "clock.arrow.circlepath"
        case .compare: "figure.strengthtraining.traditional"
        case .evidence: "chart.bar.xaxis"
        case .exception: "point.3.connected.trianglepath.dotted"
        case .visit: "note.text"
        case .today: "book.pages"
        case .month: "calendar"
        }
    }
}

extension Diary {
    func suggestions(today: Date = .now) -> [DiarySuggestion] {
        let day = demoDay ?? today
        var suggestions: [DiarySuggestion] = []
        if demoDay != nil && entries.contains(where: { $0.source == .fictional }) { suggestions.append(.month) }
        let yesterday = entries(on: day.shifted(days: -1)).filter { $0.meal?.period == .breakfast }
        if yesterday.count == 1 { suggestions.append(.yesterday) }
        let report = comparison
        if report.exception != nil { suggestions.append(.exception) }
        if watch?.status != .active && !recipes.isEmpty { suggestions.append(.compare) }
        if !report.mornings.isEmpty {
            suggestions += suggestions.count < 2 ? [.evidence, .visit] : [.visit, .evidence]
        }
        if !entries(on: day).isEmpty || !readings(on: day).isEmpty { suggestions.append(.today) }
        return suggestions
    }
}
