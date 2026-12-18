import Foundation

struct BreakfastWatch: Codable, Equatable {
    enum Status: String, Codable { case active, paused, stopped }
    var id = UUID()
    let recipeID: String
    let servings: Double
    var status = Status.active
    var frozen: Comparison?
    var previous: Comparison?
    var reviews: [BreakfastReview]?

    mutating func setStatus(_ status: Status, report: Comparison) {
        self.status = status
        id = UUID() // Responses from an earlier run must never be applied to this one.
        frozen = status == .active ? nil : report
    }
}

/// A pending answer belongs to one run and to the exact versions of both records.
struct TimingRequest: Hashable {
    let id: String
    let run: UUID
    let mealRevision: Int
    let workout: String
    let workoutRevision: Int
    let isCorrection: Bool
}

struct Morning: Codable, Equatable, Identifiable {
    enum Outcome: String, Codable {
        case breakfastFirst = "Breakfast first"
        case workoutFirst = "Workout first"
        case timeNeeded = "Check meal time"
        case timeUnknown = "Meal time unknown"
        case noWorkout = "No workout recorded"
        case notComparable = "Overlapping or multiple events"
        case missingReadings = "Incomplete glucose history"
        case differentPortion = "Different portion"

        var counted: Bool { self == .breakfastFirst || self == .workoutFirst }
    }

    let id: String
    let time: Date
    let workout: Entry?
    let outcome: Outcome
    var start: Reading?
    var end: Reading?

    var change: Double? {
        guard let start, let end else { return nil }
        return ((end.mmol - start.mmol) * 100).rounded() / 100
    }
}

struct Comparison: Codable, Equatable {
    var mornings: [Morning] = []

    var included: [Morning] { mornings.filter { $0.outcome.counted } }
    var excluded: [Morning] { mornings.filter { !$0.outcome.counted } }
    var pending: Morning? { mornings.first { $0.outcome == .timeNeeded } }
    var first: Double? { median(for: .breakfastFirst) }
    var second: Double? { median(for: .workoutFirst) }
    var mediansMatch: Bool {
        guard let first, let second else { return false }
        return abs(first - second) < 0.001
    }

    /// An actual counterexample in the group with the smaller median.
    var exception: Morning? {
        guard let first, let second, !mediansMatch else { return nil }
        let lower: Morning.Outcome = first < second ? .breakfastFirst : .workoutFirst
        let larger = max(first, second)
        return included.filter { $0.outcome == lower && ($0.change ?? -.infinity) > larger }
            .max { ($0.change ?? 0) < ($1.change ?? 0) }
    }

    func values(for order: Morning.Outcome) -> [Double] {
        mornings.filter { $0.outcome == order }.compactMap(\.change)
    }

    func orderedMornings(for order: Morning.Outcome) -> [Morning] {
        mornings.filter { $0.outcome == order && $0.change != nil }.sorted { a, b in
            if a.change == b.change { return a.time < b.time }
            return (a.change ?? 0) < (b.change ?? 0)
        }
    }

    func median(for order: Morning.Outcome) -> Double? {
        let changes = values(for: order).sorted()
        guard !changes.isEmpty else { return nil }
        let middle = changes.count / 2
        return (changes[middle] + changes[(changes.count - 1) / 2]) / 2
    }

    var summary: String {
        guard let first, let second else {
            return "I need at least one morning in each group to compare them."
        }
        if mediansMatch {
            return "The median two-hour change was \(first.change) mmol/L in both groups."
        }
        return "The median two-hour change was \(first.change) mmol/L with breakfast first and \(second.change) mmol/L with a workout first."
    }

    var note: String {
        let total = included.count
        let examples = excluded.map { "\($0.time.shortDay) (\($0.outcome.rawValue.lowercased()))" }
        let omitted = examples.isEmpty ? "" : " Excluded: " + examples.joined(separator: ", ") + "."
        return "I compared \(total) \(total == 1 ? "morning" : "mornings") with the same breakfast and portion. \(summary)\(omitted) Individual mornings varied. What else should I record to make these days easier to compare?"
    }
}

extension Diary {
    var comparison: Comparison {
        guard let watch else { return Comparison() }
        return watch.frozen ?? analyze(watch)
    }

    var pendingMorning: Morning? {
        watch?.status == .active ? comparison.pending : nil
    }

    func analyze(_ watch: BreakfastWatch, calendar: Calendar = .current) -> Comparison {
        let all = visibleEntries
        let allBreakfasts = all.filter { $0.meal?.period == .breakfast }
        let breakfasts = allBreakfasts.filter { $0.meal?.recipeID == watch.recipeID }
        guard !breakfasts.isEmpty else { return Comparison() }
        let workouts = all.filter { $0.workoutEnd != nil && calendar.component(.hour, from: $0.time) < 12 }
        let history = glucose
        let groups = Dictionary(grouping: allBreakfasts) { calendar.startOfDay(for: $0.time) }
        let sessions = Dictionary(grouping: workouts) { calendar.startOfDay(for: $0.time) }
        let results = breakfasts.sorted { $0.time > $1.time }.map { entry -> Morning in
            let day = calendar.startOfDay(for: entry.time)
            let workout = sessions[day]?.first
            func excluded(_ reason: Morning.Outcome) -> Morning {
                Morning(id: entry.id, time: entry.time, workout: workout, outcome: reason)
            }
            guard let meal = entry.meal, abs(meal.servings - watch.servings) < 0.0001 else {
                return excluded(.differentPortion)
            }
            guard meal.timing != .unknown else { return excluded(.timeUnknown) }
            guard let workout, let end = workout.workoutEnd else { return excluded(.noWorkout) }
            guard sessions[day]?.count == 1, groups[day]?.count == 1,
                  calendar.component(.hour, from: entry.time) < 12 else { return excluded(.notComparable) }
            let samples = history.on(day, calendar: calendar)
            if meal.timing == .recorded {
                // Both possible windows must have coverage. A reply can't repair a sensor gap.
                let before = workout.time.offset(minutes: -15)
                let after = end.offset(minutes: 20)
                guard samples.window(at: before) != nil, samples.window(at: after) != nil else {
                    return excluded(.missingReadings)
                }
                return excluded(.timeNeeded)
            }
            guard entry.time < workout.time || entry.time >= end else { return excluded(.notComparable) }
            guard let (start, finish) = samples.window(at: entry.time) else { return excluded(.missingReadings) }
            return Morning(id: entry.id, time: entry.time, workout: workout,
                           outcome: entry.time < workout.time ? .breakfastFirst : .workoutFirst,
                           start: start, end: finish)
        }
        return Comparison(mornings: results)
    }

    func timingRequest(for id: String, correction: Bool = false) -> TimingRequest? {
        guard let watch, watch.status == .active,
              let morning = comparison.mornings.first(where: { $0.id == id }),
              let workout = morning.workout, let meal = entry(id),
              correction || morning.outcome == .timeNeeded else { return nil }
        return TimingRequest(id: id, run: watch.id, mealRevision: meal.history.count,
                             workout: workout.id, workoutRevision: workout.history.count, isCorrection: correction)
    }

    func canAnswer(_ request: TimingRequest) -> Bool {
        timingRequest(for: request.id, correction: request.isCorrection) == request
    }

    @discardableResult
    mutating func answer(_ request: TimingRequest, time: Date?) -> Bool {
        guard canAnswer(request), let entry = entry(request.id),
              time.map({ Calendar.current.isDate($0, inSameDayAs: entry.time) && (demoDay != nil || $0 <= .now) }) ?? true else { return false }
        setMealTime(request.id, to: time)
        return true
    }
}

extension Array where Element == Reading {
    /// A comparison uses observed samples only. No interpolation across missing history.
    func window(at start: Date) -> (Reading, Reading)? {
        let end = start.offset(minutes: 120)
        func nearest(_ time: Date) -> Reading? {
            guard let sample = self.min(by: { a, b in
                let left = abs(a.time.timeIntervalSince(time)), right = abs(b.time.timeIntervalSince(time))
                if left == right { return a.time == b.time ? a.id < b.id : a.time < b.time }
                return left < right
            }), abs(sample.time.timeIntervalSince(time)) <= 7.5 * 60,
            !contains(where: { $0.time == sample.time && $0.mmol != sample.mmol }) else { return nil }
            return sample
        }
        guard let a = nearest(start), let b = nearest(end) else { return nil }
        let between = filter { $0.time >= a.time && $0.time <= b.time }.sorted { $0.time < $1.time }
        guard !zip(between, between.dropFirst()).contains(where: { $1.time.timeIntervalSince($0.time) > 20 * 60 }) else {
            return nil
        }
        return (a, b)
    }
}
