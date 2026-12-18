import Foundation

extension DemoDiary {
    /// Thirty completed local dates, plus the separate interactive breakfast case.
    /// Always start from the fictional fixture. This builder accepts no user records.
    static func month(day: Date = .now, staged: Bool = false) -> Diary {
        var diary = make(day: day, staged: staged)
        let anchor = Calendar.current.startOfDay(for: day)
        let breakfasts = [("Berry yogurt", 34), ("Avocado toast", 44), ("Rye bread & eggs", 38),
                          ("Banana pancakes", 56), ("Apple muesli", 51), ("Scrambled eggs & toast", 32)]
        let lunches = [("Chicken rice bowl", 61), ("Tomato pasta", 73), ("Salmon & potatoes", 46),
                       ("Lentil soup & bread", 49), ("Falafel wrap", 58), ("Mushroom risotto", 64),
                       ("Tofu noodle bowl", 55)]
        let dinners = [("Bean chili", 46), ("Vegetable curry", 65), ("Turkey sandwich", 42),
                       ("Grilled fish & rice", 58), ("Pesto gnocchi", 68), ("Chicken tacos", 49)]
        let snacks = [("Pear", 22), ("Skyr & berries", 15), ("Apple", 20), ("Banana", 25)]
        let sessions = [("Strength training", 55), ("Cycling", 42), ("Evening walk", 35),
                        ("Swimming", 40), ("Running", 32)]
        for index in 1...30 {
            let date = anchor.shifted(days: -index)
            let prefix = "month-\(index)-"
            let scripted = index <= 6
            var peaks = [(Date, Double)]()
            func add(_ id: String, _ time: Date, _ details: Details) {
                diary.entries.append(Entry(id: prefix + id, source: .fictional, time: time, details: details))
            }
            func meal(_ food: (String, Int), _ period: MealPeriod, _ hour: Int, _ minute: Int) {
                let time = date.at(hour, minute)
                let carbs = Double(food.1)
                add(period.rawValue, time, .meal(Meal(name: food.0, period: period, carbs: carbs)))
                peaks.append((time, 1.15 + Double((index + food.1) % 8) * 0.39))
            }
            if !scripted { meal(breakfasts[index % breakfasts.count], .breakfast, 7 + index % 2, (index * 7) % 55) }
            meal(lunches[index % lunches.count], .lunch, 12, 10 + (index * 9) % 47)
            if !index.isMultiple(of: 3) { meal(snacks[index % snacks.count], .snack, 15, 10 + (index * 5) % 46) }
            meal(dinners[(index + index / 3) % dinners.count], .dinner, 18 + index % 2, index * 13 % 50)
            if !scripted, [1, 3, 5, 6].contains(index % 7) {
                let workout = sessions[index % sessions.count]
                add("exercise", date.at(16 + index % 2, index * 5 % 40),
                    .workout(Workout(name: workout.0, minutes: workout.1)))
            }
            // Independent, illustrative log entries. Never derive units from glucose or food.
            add("log-a", date.at(12, 5 + index * 9 % 47),
                .injection(Injection(name: "Demo insulin", units: [3, 5, 4, 3.5][index % 4])))
            add("log-b", date.at(21, 30 + index % 15),
                .injection(Injection(name: "Demo insulin", units: [7, 8, 7.5][index % 3])))

            // Iterate absolute time between calendar midnights, including DST changes.
            let end = date.shifted(days: 1)
            var time = date
            while time < end {
                defer { time = time.offset(minutes: 5) }
                if scripted, time >= date.at(6), time <= date.at(12) { continue }
                let minute = time.timeIntervalSince(date) / 60
                let phase = Double(index) * 0.77
                var value = 5.9 + 0.65 * sin(minute / 112 + phase) + 0.28 * cos(minute / 29 - phase)
                value += 0.14 * sin(minute / 11 + phase) + 0.1 * cos(minute / 6)
                for (event, amplitude) in peaks {
                    let elapsed = time.timeIntervalSince(event) / 60
                    if elapsed >= 0 && elapsed < 270 {
                        let t = elapsed / 63
                        value += amplitude * t * t * exp(2 - 2 * t)
                    }
                }
                diary.sensor.append(Reading(id: prefix + String(Int(minute)), time: time,
                                            mmol: (value * 10).rounded() / 10, source: .fictional))
            }
        }
        diary.sensor.sort(by: Reading.ordered)
        return diary
    }
}
