import Foundation

/// A one-time reminder for tomorrow's breakfast. It cannot create an entry.
struct BreakfastReminder: Codable, Equatable {
    static let notificationID = "diary.morning"
    let due: Date
    let question: UUID
}

extension Diary {
    var notificationDates: [String: Date] {
        guard demoDay == nil else { return [:] }
        var dates = Dictionary(uniqueKeysWithValues: reminderDates.map { ("log-check." + $0.key, $0.value) })
        if let breakfastReminder { dates[BreakfastReminder.notificationID] = breakfastReminder.due }
        return dates
    }

    func missingBreakfastTimes(now: Date = .now, calendar: Calendar = .current) -> Int {
        guard demoDay == nil, let watch, watch.status == .active else { return 0 }
        let first = calendar.startOfDay(for: now).shifted(days: -6, calendar: calendar)
        let days = visibleEntries.compactMap { item -> Date? in
            guard item.time >= first, item.time <= now, let meal = item.meal,
                  meal.period == .breakfast, meal.recipeID == watch.recipeID,
                  meal.timing != .confirmed, abs(meal.servings - watch.servings) < 0.0001 else { return nil }
            return calendar.startOfDay(for: item.time)
        }
        return Set(days).count
    }

    func shouldOfferBreakfastReminder(now: Date = .now) -> Bool {
        guard !hasBreakfastReminder(now: now), nextReminderOffer.map({ now >= $0 }) ?? true else { return false }
        return missingBreakfastTimes(now: now) >= 2
    }

    func hasBreakfastReminder(now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard demoDay == nil, let reminder = breakfastReminder,
              let watch, watch.status == .active, reminder.question == watch.id,
              now < reminder.due.at(12, calendar: calendar) else { return false }
        return !visibleEntries.contains {
            $0.meal?.period == .breakfast && calendar.isDate($0.time, inSameDayAs: reminder.due)
        }
    }

    func breakfastReminderDue(now: Date = .now) -> Bool {
        guard let reminder = breakfastReminder, now >= reminder.due else { return false }
        return hasBreakfastReminder(now: now)
    }

    @discardableResult
    mutating func scheduleBreakfastReminder(at clock: Date, for question: UUID,
                                            now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard demoDay == nil, let watch, watch.status == .active, watch.id == question else { return false }
        let hour = calendar.component(.hour, from: clock)
        guard hour < 12 else { return false }
        let target = now.shifted(days: 1, calendar: calendar)
            .at(hour, calendar.component(.minute, from: clock), calendar: calendar)
        guard calendar.component(.hour, from: target) == hour else { return false }
        breakfastReminder = BreakfastReminder(due: target, question: question)
        nextReminderOffer = now.shifted(days: 7, calendar: calendar)
        return true
    }
}
