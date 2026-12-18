import Foundation
import UserNotifications

extension Diary {
    /// Called only at creation, never by an import, diary restoration or an edit.
    mutating func addMeal(_ entry: Entry, now: Date = .now, calendar: Calendar = .current) {
        guard self.entry(entry.id) == nil else { return }
        entries.append(entry)
        guard demoDay == nil, entry.source == .manual || entry.source == .recipe,
              let meal = entry.meal, meal.period == reminderMeal, meal.timing == .confirmed,
              (0...3600).contains(now.timeIntervalSince(entry.time)),
              calendar.isDate(entry.time, inSameDayAs: now),
              !hasNearbyInjection(entry), reminderResponses[entry.id] == nil else { return }
        let due = now.offset(minutes: 15)
        guard calendar.isDate(due, inSameDayAs: entry.time) else { return }
        reminderDates[entry.id] = due
    }

    /// Suppress a log check if an injection is already recorded near this meal.
    /// This does not assign that injection to the meal or assess treatment.
    private func hasNearbyInjection(_ meal: Entry) -> Bool {
        entries.contains { item in
            guard case .injection = item.details else { return false }
            return abs(meal.time.timeIntervalSince(item.time)) <= 90 * 60
        }
    }

    // Re-evaluate the whole check at each action, including the final confirmation.
    // A view can outlive a date boundary, an edit or a two-hour response window.
    private func isValidCheck(_ id: String, due: Date, now: Date, calendar: Calendar) -> Bool {
        guard let item = entry(id), let meal = item.meal, reminderResponses[id] == nil,
              meal.period == reminderMeal, !hasNearbyInjection(item),
              now.timeIntervalSince(due) < 7200 else { return false }
        if demoDay != nil { return true }
        return meal.timing == .confirmed && calendar.isDate(item.time, inSameDayAs: now)
            && (0...75 * 60).contains(due.timeIntervalSince(item.time))
    }

    func canRespondToCheck(_ id: String, now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let due = reminderDates[id], now >= due else { return false }
        return isValidCheck(id, due: due, now: now, calendar: calendar)
    }

    func pendingCheck(now: Date = .now) -> Entry? {
        let next = reminderDates.filter { canRespondToCheck($0.key, now: now) }.min { $0.value < $1.value }
        return next.flatMap { entry($0.key) }
    }

    mutating func clearInvalidChecks(now: Date = .now) {
        reminderDates = reminderDates.filter { isValidCheck($0.key, due: $0.value, now: now, calendar: .current) }
        if !hasBreakfastReminder(now: now) { breakfastReminder = nil }
    }

    @discardableResult
    mutating func resolveCheck(_ id: String, as response: CheckResponse, now: Date = .now) -> Bool {
        guard canRespondToCheck(id, now: now) else { return false }
        reminderResponses[id] = response
        reminderDates.removeValue(forKey: id)
        return true
    }

    mutating func saveConfirmedInjection(_ item: Entry, forCheck id: String, now: Date = .now) -> Bool {
        guard case .injection(let injection) = item.details, item.source == .manual, entry(item.id) == nil,
              !injection.name.trimmed.isEmpty, injection.units.isFinite, injection.units > 0,
              demoDay != nil || item.time <= now, resolveCheck(id, as: .reviewed, now: now) else { return false }
        entries.append(item)
        return true
    }
}

enum LogNotifications {
    static func requestAccess() async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: .alert)
    }

    static func sync(from old: [String: Date], to new: [String: Date]) async throws {
        let center = UNUserNotificationCenter.current()
        let removed = old.compactMap { id, date in new[id] != date ? id : nil }
        if !removed.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: removed)
            center.removeDeliveredNotifications(withIdentifiers: removed)
        }
        for (id, due) in new where old[id] != due && due > .now {
            let content = UNMutableNotificationContent()
            content.title = "Diary check-in"
            content.body = id == BreakfastReminder.notificationID ? "Time for your morning diary reminder." : "There’s a log entry to review."
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, due.timeIntervalSinceNow), repeats: false)
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            try await center.add(request)
        }
    }
}
