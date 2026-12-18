import Foundation

enum CheckResponse: String, Codable {
    case elsewhere, unsure, reviewed
}

struct Diary: Codable, Equatable {
    var entries: [Entry] = []
    var sensor: [Reading] = []
    var libreLink: LibreLink?
    var healthLink: HealthLink?
    var recipes: [Recipe] = []
    var watch: BreakfastWatch?
    var notes = ""
    var editedSummary: String?
    var summaryBasis: String?
    var includeComparison = false
    var reminderMeal: MealPeriod?
    var reminderResponses: [String: CheckResponse] = [:]
    var reminderDates: [String: Date] = [:]
    var breakfastReminder: BreakfastReminder?
    var nextReminderOffer: Date?
    var dismissedPairs: Set<String> = []
    var demoDay: Date?
    var reviewRange: ClosedRange<Double>?
    var displayRange: ClosedRange<Double>?
    var includeRange = false

    /// A nutrition source stays intact. A match hides it only while another entry refers to it.
    var visibleEntries: [Entry] {
        let linked = Set(entries.compactMap { $0.meal?.nutritionID })
        guard !linked.isEmpty else { return entries }
        var nutrition: [String: Double] = [:]
        for item in entries where linked.contains(item.id) {
            nutrition[item.id] = item.meal?.carbs
        }
        return entries.filter { !linked.contains($0.id) }.map { entry in
            guard var meal = entry.meal, let id = meal.nutritionID,
                  let carbs = nutrition[id] else { return entry }
            var shown = entry
            meal.carbs = carbs
            shown.value.details = .meal(meal)
            return shown
        }
    }

    var glucose: GlucoseHistory { GlucoseHistory(diary: self) }
    var readings: [Reading] { glucose.all }

    func entry(_ id: String) -> Entry? { entries.first { $0.id == id } }

    func entries(on day: Date, calendar: Calendar = .current) -> [Entry] {
        visibleEntries.filter { calendar.isDate($0.time, inSameDayAs: day) }.sorted { $0.time > $1.time }
    }

    func readings(on day: Date, calendar: Calendar = .current) -> [Reading] {
        glucose.on(day, calendar: calendar)
    }

    /// Removes an entry that the person added. Imported entries (LibreView, LibreLinkUp, Apple Health) stay,
    /// because the next sync would add them again.
    mutating func remove(_ id: String) {
        guard let entry = entry(id), entry.canDelete else { return }
        entries.removeAll { $0.id == id }
    }

    mutating func correct(_ id: String, to replacement: Record) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].correct(to: replacement)
    }

    mutating func setMealTime(_ id: String, to time: Date?) {
        guard let entry = entry(id), var meal = entry.meal else { return }
        meal.timing = time == nil ? .unknown : .confirmed
        var record = entry.value
        record.time = time ?? entry.original.time
        record.details = .meal(meal)
        correct(id, to: record)
    }

    func possibleMatch(for entry: Entry, includeDismissed: Bool = false, calendar: Calendar = .current) -> Entry? {
        guard !entry.source.isHealth, let meal = entry.meal, meal.nutritionID == nil else { return nil }
        return visibleEntries.filter { candidate in
            guard candidate.source.isHealth, let other = candidate.meal, other.carbs != nil,
                  calendar.isDate(candidate.time, inSameDayAs: entry.time),
                  abs(candidate.time.timeIntervalSince(entry.time)) <= 3 * 3600,
                  includeDismissed || !dismissedPairs.contains(entry.id + "|" + candidate.id) else { return false }
            if let a = meal.carbs, let b = other.carbs { return abs(a - b) <= max(5, a * 0.2) }
            return true
        }.min { abs($0.time.timeIntervalSince(entry.time)) < abs($1.time.timeIntervalSince(entry.time)) }
    }

    mutating func match(meal id: String, with nutritionID: String?) {
        guard let entry = entry(id), !entry.source.isHealth, var meal = entry.meal else { return }
        if let nutritionID {
            guard let source = self.entry(nutritionID), source.source.isHealth, source.meal?.carbs != nil,
                  !entries.contains(where: { $0.meal?.nutritionID == nutritionID }) else { return }
        }
        meal.nutritionID = nutritionID
        var value = entry.value
        value.details = .meal(meal)
        correct(id, to: value)
    }
}
