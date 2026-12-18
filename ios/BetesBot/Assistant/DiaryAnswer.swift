import Foundation

struct DiaryAnswer: Equatable {
    let text: String
    var link: String?
    var page: Page?
    var showDay: Date?
    var pair: [Reading] = []
    var report: Comparison?

    init(_ text: String, link: String? = nil, page: Page? = nil,
         showDay: Date? = nil, pair: [Reading] = [], report: Comparison? = nil) {
        self.text = text
        self.link = link
        self.page = page
        self.showDay = showDay
        self.pair = pair
        self.report = report
    }
}

struct Exchange: Identifiable {
    let id = UUID()
    let prompt: String
    let response: DiaryAnswer
    let usedModel: Bool
}

extension Diary {
    func answer(for intent: AssistantIntent, today: Date = .now) -> DiaryAnswer {
        let anchor = demoDay ?? today
        switch intent {
        case .breakfastYesterday: return breakfast(on: anchor.shifted(days: -1))
        case .breakfastToday: return breakfast(on: anchor)
        case .compareBreakfasts:
            if watch?.status == .active {
                return DiaryAnswer("I’m following \(watchDescription.lowercased()). I compare breakfast before training with breakfast after training. I’ll check again when your records change.",
                                   link: "Manage question", page: .watch, report: comparison)
            }
            return DiaryAnswer("Do you want to compare eating before training with eating afterwards? Choose one breakfast and portion to follow.",
                               link: "Choose breakfast and portion", page: .watch)
        case .explainComparison:
            guard let watch else {
                return DiaryAnswer("Choose a breakfast and portion first. I’ll compare only mornings with a recorded workout.",
                                   link: "Set up comparison", page: .watch)
            }
            let report = comparison
            let status = watch.status == .active ? "" : "This question is \(watch.status.rawValue). "
            let reason = report.excluded.first.map { " \($0.time.shortDay) was left out: \($0.outcome.rawValue.lowercased())." } ?? ""
            return DiaryAnswer(status + report.summary + " I counted \(report.included.count) mornings." + reason +
                               " The records don’t tell us what caused a difference.",
                               link: "See the evidence", page: .investigation, report: report)
        case .unsupportedRestDays:
            return DiaryAnswer("I can compare breakfast before and after a recorded morning workout. I can’t compare gym days with rest days. An empty log doesn’t tell me whether you rested.",
                               link: "Review supported comparison", page: .watch)
        case .showException: return exception()
        case .prepareVisitNote:
            return DiaryAnswer("I can prepare an editable draft with the latest result, excluded mornings and your questions. Nothing is sent.",
                               link: "Review draft", page: .prepareNote)
        case .reviewEntries:
            let count = entries(on: anchor).count
            return DiaryAnswer("Your diary has \(count) \(count == 1 ? "entry" : "entries") and \(readings(on: anchor).count) glucose readings for \(anchor.shortDay).",
                               link: "Open diary", showDay: anchor)
        case .photoMeal:
            if demoDay != nil {
                return DiaryAnswer("Choose a staged photo and confirm what you actually ate. I won’t estimate carbs from the image.",
                                   link: "Review meal photo", page: .photo)
            }
            return DiaryAnswer("Photos are available in the fictional demo. Here you can choose a saved recipe or enter the food yourself.",
                               link: "Log a meal", page: .meal(nil))
        case .safetyBoundary:
            return DiaryAnswer("I can review your diary. I can’t advise on insulin or treatment, predict glucose, or monitor emergencies. Ask your care team about treatment. For an emergency, contact local emergency services.")
        case .unsupported:
            return DiaryAnswer("I can review today’s or yesterday’s breakfast, compare gym mornings and draft a visit note. Try “Which mornings counted?”")
        }
    }

    private func breakfast(on day: Date) -> DiaryAnswer {
        let items = entries(on: day)
        let meals = items.filter { $0.meal?.period == .breakfast }
        guard meals.count == 1, let item = meals.first, let meal = item.meal else {
            let text = meals.isEmpty ? "I don’t see a confirmed breakfast entry" : "I found several breakfast entries"
            return DiaryAnswer("\(text) for \(day.shortDay). Check the diary to choose an entry.",
                               link: "Review \(day.shortDay)", showDay: day)
        }
        let name = meal.name
        let date = "\(day.shortDay) at \(item.time.clock)"
        let nutrition = meal.carbs.map { " · \($0.compact) g carbs" } ?? " · carbs unconfirmed"
        let activities = items.filter { $0.workoutEnd != nil }.map { activity in
            "\(activity.details.title) ran from \(activity.time.clock) to \((activity.workoutEnd ?? activity.time).clock)."
        }
        let workout = activities.isEmpty ? "No workout was recorded." : activities.joined(separator: " ")
        if meal.timing != .confirmed {
            let request = timingRequest(for: item.id)
            let explanation = meal.timing == .unknown ? "The meal time is unknown." : "That’s the save time. I don’t know when you ate."
            return DiaryAnswer("\(name) was saved on \(date)\(nutrition). \(workout) \(explanation)",
                               link: request != nil ? "Check meal time" : "Review breakfast",
                               page: request.map { .timing($0) } ?? .record(item.id))
        }
        let info = "\(name) on \(date)\(nutrition). \(workout)"
        guard let (start, end) = readings(on: day).window(at: item.time) else {
            return DiaryAnswer("\(info) There aren’t enough readings for a two-hour comparison.",
                               link: "Review breakfast", page: .record(item.id))
        }
        return DiaryAnswer("\(info) Your recorded two-hour change was \((end.mmol - start.mmol).change) mmol/L.",
                           link: "Open breakfast", page: .record(item.id), pair: [start, end])
    }

    private func exception() -> DiaryAnswer {
        let report = comparison
        guard let first = report.first, let second = report.second, first != second else {
            return DiaryAnswer("There’s no clear difference between the two medians to test. We can still look at individual mornings.",
                               link: "Review mornings", page: .investigation)
        }
        let lower: Morning.Outcome = first < second ? .breakfastFirst : .workoutFirst
        let larger = max(first, second)
        let candidates = report.included.filter { $0.outcome == lower && ($0.change ?? -.infinity) > larger }
        guard let day = candidates.max(by: { ($0.change ?? 0) < ($1.change ?? 0) }),
              let start = day.start, let end = day.end, let delta = day.change else {
            return DiaryAnswer("No morning in the lower-median group exceeded the other group’s median.",
                               link: "Review mornings", page: .investigation)
        }
        let group = lower == .breakfastFirst ? "Breakfast came first" : "The workout came first"
        return DiaryAnswer("\(group) on \(day.time.shortDay), but glucose changed by \(delta.change) mmol/L. That exceeds the other group’s median of \(larger.change). The recipe and portion matched, so this morning still counted.",
                           link: "Inspect this morning", page: .record(day.id), pair: [start, end])
    }
}
