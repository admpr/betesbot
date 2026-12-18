import Foundation

/// A proposal can only open the review screen. The diary changes only after the person confirms.
enum MealTimeProposal: Hashable {
    case at(Date)
    case unknown
}

extension Diary {
    func proposal(for request: TimingRequest, reply: TimingReply, now: Date = .now) -> MealTimeProposal? {
        guard canAnswer(request), let breakfast = entry(request.id),
              let workout = entry(request.workout), let finish = workout.workoutEnd else { return nil }
        let time: Date
        switch reply {
        case .clock(let hour, let minute):
            guard (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
            time = breakfast.time.at(hour, minute)
            guard Calendar.current.component(.hour, from: time) == hour,
                  Calendar.current.component(.minute, from: time) == minute else { return nil }
        case .minutesAfter(let minutes):
            guard (1..<1440).contains(minutes) else { return nil }
            time = finish.offset(minutes: minutes)
        case .minutesBefore(let minutes):
            guard (1..<1440).contains(minutes) else { return nil }
            time = workout.time.offset(minutes: -minutes)
        case .unknown: return .unknown
        case .needsClarification: return nil
        }
        guard Calendar.current.isDate(time, inSameDayAs: breakfast.time),
              demoDay != nil || time <= now else { return nil }
        return .at(time)
    }

    func mealTimeAnswer(to text: String, following last: DiaryAnswer?) -> DiaryAnswer? {
        let reply = MealTimeLanguage.parse(text)
        let request: TimingRequest
        if case .timing(let earlier, _) = last?.page {
            guard reply != .needsClarification else { return nil }
            guard canAnswer(earlier) else {
                return DiaryAnswer("That check-in has closed. Open the diary if you want to make a correction.",
                                   link: "Open diary", showDay: entry(earlier.id)?.time ?? demoDay ?? .now)
            }
            request = earlier
        } else {
            // With no question in context, require an explicit statement about eating.
            let words = text.lowercased()
            guard words.contains("i ate") || words.contains("breakfast was") || words.contains("i had breakfast"),
                  let pending = pendingMorning, let current = timingRequest(for: pending.id) else { return nil }
            request = current
        }
        guard let proposed = proposal(for: request, reply: reply), let item = entry(request.id) else { return nil }
        let proposedText = switch proposed {
        case .at(let date): "I understood \(date.clock) for \(item.details.title.lowercased()) on \(date.shortDay)."
        case .unknown: "I’ll leave \(item.details.title.lowercased()) on \(item.time.shortDay) out of the comparison."
        }
        return DiaryAnswer(proposedText + " Review this before I change the diary.",
                           link: "Review answer", page: .timing(request, proposal: proposed))
    }
}
