import Foundation

/// Only fictional comparison data, counts and optional presentation totals can leave the phone.
struct DemoAISnapshot: Codable, Equatable, Sendable {
    struct Month: Codable, Equatable, Sendable {
        var meals = 0
        var carbs = 0
        var workouts = 0
        var minutes = 0
        var injectionLogs = 0
        var readings = 0

        init?(diary: Diary) {
            guard let day = diary.demoDay, diary.entries.contains(where: { $0.source == .fictional }) else { return nil }
            let dates = day.shifted(days: -30)..<day
            var grams = 0.0
            for entry in diary.visibleEntries where dates.contains(entry.time) {
                switch entry.details {
                case .meal(let meal):
                    meals += 1
                    grams += meal.carbs ?? 0
                case .workout(let workout):
                    workouts += 1
                    minutes += workout.minutes
                case .injection: injectionLogs += 1
                default: break
                }
            }
            carbs = Int(grams.rounded())
            readings = diary.sensor.count { dates.contains($0.time) && $0.source != .libreLinkUp }
        }

        var summary: String {
            "The last 30 fictional days include \(workouts) workouts (\(minutes) minutes), \(meals) meals and snacks, \(injectionLogs) injection logs and \(readings) glucose readings."
        }
    }

    struct Counts: Codable, Equatable, Sendable {
        let entries: Int
        let readings: Int
    }

    struct Summary: Codable, Equatable, Sendable {
        let day: Int
        let outcome: String
        let mealTime: String?
        let workoutStart: String?
        let workoutEnd: String?
        let start: Double?
        let end: Double?
        let change: Double?

        // The wire format requires explicit nulls for unavailable facts.
        func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(day, forKey: .day)
            try values.encode(outcome, forKey: .outcome)
            try values.encode(mealTime, forKey: .mealTime)
            try values.encode(workoutStart, forKey: .workoutStart)
            try values.encode(workoutEnd, forKey: .workoutEnd)
            try values.encode(start, forKey: .start)
            try values.encode(end, forKey: .end)
            try values.encode(change, forKey: .change)
        }
    }

    let status: String
    let first: Double?
    let second: Double?
    let pending: Bool
    let mornings: [Summary]
    let today: Counts
    let yesterday: Counts
    let month: Month?

    init?(diary: Diary) {
        guard let demoDay = diary.demoDay, diary.libreLink == nil, diary.healthLink == nil,
              !diary.sensor.contains(where: { $0.source == .libreLinkUp }) else { return nil }
        month = Month(diary: diary)
        let calendar = Calendar.current
        let anchor = calendar.startOfDay(for: demoDay)
        let comparison = diary.comparison

        func counts(on day: Date) -> Counts {
            Counts(entries: diary.entries(on: day, calendar: calendar).count,
                   readings: diary.readings(on: day, calendar: calendar).count)
        }

        func clock(_ date: Date) -> String {
            String(format: "%02d:%02d", calendar.component(.hour, from: date),
                   calendar.component(.minute, from: date))
        }

        status = diary.watch?.status.rawValue ?? "none"
        first = comparison.first
        second = comparison.second
        pending = diary.watch?.status == .active && comparison.pending != nil
        today = counts(on: anchor)
        yesterday = counts(on: anchor.shifted(days: -1, calendar: calendar))

        var summaries = [Summary]()
        for morning in comparison.mornings.sorted(by: { $0.time > $1.time }) {
            let date = calendar.startOfDay(for: morning.time)
            guard let day = calendar.dateComponents([.day], from: anchor, to: date).day,
                  (-365...0).contains(day) else { continue }
            // A frozen comparison can outlive a correction to the original meal.
            let entry = diary.entry(morning.id)
            let confirmed = entry?.meal?.timing == .confirmed && entry?.time == morning.time
            summaries.append(Summary(
                day: day, outcome: morning.outcome.rawValue,
                mealTime: confirmed ? clock(morning.time) : nil,
                workoutStart: morning.workout.map { clock($0.time) },
                workoutEnd: morning.workout?.workoutEnd.map(clock),
                start: morning.start?.mmol, end: morning.end?.mmol, change: morning.change
            ))
            if summaries.count == 14 { break }
        }
        mornings = summaries
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(status, forKey: .status)
        try values.encode(first, forKey: .first)
        try values.encode(second, forKey: .second)
        try values.encode(pending, forKey: .pending)
        try values.encode(mornings, forKey: .mornings)
        try values.encode(today, forKey: .today)
        try values.encode(yesterday, forKey: .yesterday)
        try values.encodeIfPresent(month, forKey: .month)
    }
}
