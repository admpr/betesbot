import Foundation

/// All values here are fictional. The same sensor trace supports every answer in the photo demo.
enum DemoDiary {
    static let oats = Recipe(id: "oats", name: "Overnight oats", unit: "jar", carbs: 48,
                             ingredients: "Rolled oats, yogurt, milk, blueberries and strawberries")
    static let photoID = "seventh-breakfast"
    static let nutritionID = "seventh-import"
    static let workoutID = "seventh-workout"

    static func make(day: Date = .now, staged: Bool = false) -> Diary {
        var diary = Diary()
        let today = Calendar.current.startOfDay(for: day)
        diary.demoDay = today
        diary.recipes = [oats, Recipe(id: "toast", name: "Avocado toast", unit: "slice", carbs: 22,
                                      ingredients: "Sourdough bread and avocado")]
        diary.watch = BreakfastWatch(recipeID: oats.id, servings: 1)
        diary.includeComparison = true
        for (index, change) in [0.4, 0.6, 0.8, 1.4, 2.0, 1.8].enumerated() {
            addMorning(day: today.shifted(days: index - 6), index: index,
                       mealFirst: index.isMultiple(of: 2), change: change, to: &diary)
        }
        let nutrition = Meal(name: "Breakfast", period: .breakfast, carbs: oats.carbs, timing: .recorded)
        diary.entries.append(Entry(id: nutritionID, source: .health("Kalorické Tabulky"),
                                    time: today.at(9, 30), details: .meal(nutrition)))
        if !staged {
            let baseline = diary.comparison
            diary.entries.append(photoEntry(day: today))
            diary.match(meal: photoID, with: nutritionID)
            diary.recordReview(after: baseline, trigger: "One jar of oats was linked to the saved breakfast.")
            let linked = diary.comparison
            addWorkout(to: &diary)
            diary.recordReview(after: linked, trigger: "A morning workout was added.")
            let withWorkout = diary.comparison
            addTrace(to: &diary)
            diary.recordReview(after: withWorkout, trigger: "Glucose history arrived for the workout day.")
        }
        return diary
    }

    static func photoEntry(day: Date) -> Entry {
        let meal = Meal(name: oats.name, period: .breakfast, carbs: oats.carbs,
                        recipeID: oats.id, unit: oats.unit, timing: .recorded, hasDemoPhoto: true)
        return Entry(id: photoID, source: .photo, time: day.at(9, 30), details: .meal(meal),
                     note: "One jar. The other is for tomorrow.")
    }

    static func addWorkout(to diary: inout Diary) {
        guard let day = diary.demoDay, diary.entry(workoutID) == nil else { return }
        diary.entries.append(workout(day: day, id: workoutID))
    }

    static func addTrace(to diary: inout Diary) {
        guard let day = diary.demoDay, !diary.sensor.contains(where: { $0.id == "current-0" }) else { return }
        // Minutes since 06:00. 07:45 → 09:45 is 5.6 → 7.8. 09:20 → 11:20 is 6.7 → 7.1.
        let anchors: [(Int, Double)] = [
            (0, 5.4), (20, 5.7), (40, 5.5), (65, 6.1), (80, 6.0), (105, 5.6),
            (125, 5.9), (140, 5.4), (160, 4.9), (175, 5.2), (185, 5.9), (200, 6.7),
            (215, 7.1), (225, 7.8), (240, 8.6), (255, 8.9), (275, 8.3), (290, 7.5),
            (305, 7.7), (320, 7.1), (335, 6.4), (350, 6.0), (360, 6.2)
        ]
        for minute in stride(from: 0, through: 360, by: 5) {
            guard let next = anchors.firstIndex(where: { $0.0 >= minute }) else { continue }
            let a = anchors[max(next - 1, 0)]
            let b = anchors[next]
            let t = Double(minute - a.0) / Double(max(1, b.0 - a.0))
            let value = a.1 + (b.1 - a.1) * (1 - cos(.pi * t)) / 2
            diary.sensor.append(Reading(id: "current-\(minute)", time: day.at(6).offset(minutes: minute),
                                        mmol: (value * 10).rounded() / 10))
        }
        diary.sensor.sort { $0.time < $1.time }
    }

    /// Simulates a late sync, without manufacturing tomorrow's data.
    static func addEarlierMorning(to diary: inout Diary) {
        guard let day = diary.demoDay, diary.entry("meal-7") == nil else { return }
        addMorning(day: day.shifted(days: -7), index: 7, mealFirst: true, change: 0.7, to: &diary)
        diary.sensor.sort { $0.time < $1.time }
    }

    private static func workout(day: Date, id: String) -> Entry {
        Entry(id: id, source: .health("Apple Health"), time: day.at(8),
              details: .workout(Workout(name: "Strength training", minutes: 60)))
    }

    private static func addMorning(day: Date, index: Int, mealFirst: Bool, change: Double, to diary: inout Diary) {
        let start = mealFirst ? day.at(7, 45) : day.at(9, 20)
        let meal = Meal(name: oats.name, period: .breakfast, carbs: oats.carbs, recipeID: oats.id, unit: oats.unit)
        diary.entries.append(Entry(id: "meal-\(index)", source: .recipe, time: start, details: .meal(meal)))
        diary.entries.append(workout(day: day, id: "gym-\(index)"))
        for minute in stride(from: 0, through: 360, by: 5) {
            let time = day.at(6).offset(minutes: minute)
            let t = time.timeIntervalSince(start) / 7200
            let baseline = 5.5 + Double(index % 4) * 0.4
            let rise = t < 0 ? 0.4 * sin(t * 7) :
                t <= 1 ? change * t + sin(t * .pi) * (1.3 + Double(index % 3) * 0.35) :
                change * exp(1 - t) + 0.2 * sin(t * 2 * .pi)
            diary.sensor.append(Reading(id: "past-\(index)-\(minute)", time: time,
                                        mmol: ((baseline + rise) * 10).rounded() / 10))
        }
    }
}
