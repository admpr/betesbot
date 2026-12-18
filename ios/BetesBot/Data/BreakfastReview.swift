import Foundation

/// A short local account of the last decisions for this question. It contains no prompts, images or tokens.
struct BreakfastReview: Identifiable, Codable, Equatable {
    enum Decision: String, Codable {
        case wait, ask, include, exclude, revise, unchanged

        var title: String {
            switch self {
            case .wait: "Waiting for records"
            case .ask: "Asked about meal time"
            case .include: "Updated the comparison"
            case .exclude: "Left a morning out"
            case .revise: "Rechecked the comparison"
            case .unchanged: "No change to the result"
            }
        }
    }

    var id = UUID()
    let date: Date
    let trigger: String
    let decision: Decision
    let explanation: String
    let mealID: String?

    /// An unrelated entry or the same import twice should never create another review.
    init?(previous: Comparison, current: Comparison, trigger: String, date: Date = .now) {
        guard previous != current else { return nil }
        self.date = date
        self.trigger = trigger
        let prior = Dictionary(uniqueKeysWithValues: previous.mornings.map { ($0.id, $0) })
        let latest = Dictionary(uniqueKeysWithValues: current.mornings.map { ($0.id, $0) })
        let changed = current.mornings.filter { prior[$0.id] != $0 }
        let removed = previous.mornings.filter { latest[$0.id] == nil }
        let pending = changed.first { $0.outcome == .timeNeeded }
        let key = pending ?? changed.first ?? removed.first
        mealID = key?.id
        if let pending {
            decision = .ask
            explanation = "The workout and both two-hour windows are available for \(pending.time.shortDay). The saved time alone can’t tell me when you ate."
        } else if changed.count + removed.count > 1 {
            decision = .revise
            explanation = "I checked \(changed.count + removed.count) changed entries. \(current.included.count) mornings now count and \(current.excluded.count) are left out."
        } else if let one = changed.first {
            let when = one.time.shortDay
            switch one.outcome {
            case .noWorkout:
                decision = .wait
                explanation = "There’s no morning workout for \(when). That doesn’t tell me it was a rest day."
            case .missingReadings:
                decision = .wait
                explanation = "I don’t have consistent readings across the required windows for \(when). Asking about the meal won’t fill a gap."
            case .timeUnknown:
                decision = .exclude
                explanation = "I kept the meal on \(when) and left it out of the comparison. I won’t ask again about this breakfast."
            case .differentPortion:
                decision = .exclude
                explanation = "The portion on \(when) differs from the one you chose to follow."
            case .notComparable:
                decision = .exclude
                explanation = "I couldn’t isolate one breakfast and one morning workout in a clear order on \(when)."
            case .breakfastFirst, .workoutFirst:
                decision = prior[one.id]?.outcome.counted == true ? .revise : .include
                let difference = one.change.map { " The two-hour change was \($0.change) mmol/L." } ?? ""
                let group = one.outcome == .breakfastFirst ? "Breakfast came first" : "The workout came first"
                explanation = "\(group) on \(when)." + difference + (current.mediansMatch ? " The medians now match." : "")
            case .timeNeeded:
                // A newly actionable question is handled before any batch summary above.
                return nil
            }
        } else if let removed = removed.first {
            decision = .exclude
            explanation = "The entry on \(removed.time.shortDay) no longer matches the saved breakfast."
        } else {
            decision = .unchanged
            explanation = "The order of the records changed. The same mornings still count."
        }
    }
}

extension Diary {
    mutating func recordReview(after old: Comparison, trigger: String, at date: Date = .now) {
        guard watch?.status == .active else { return }
        let current = comparison
        guard let review = BreakfastReview(previous: old, current: current, trigger: trigger, date: date) else { return }
        var events = watch?.reviews ?? []
        events.insert(review, at: 0)
        watch?.reviews = Array(events.prefix(12))
        watch?.previous = old
    }
}
