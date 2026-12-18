import Foundation

enum DiaryMode: String, Codable, CaseIterable {
    case demo, personal

    var name: String { self == .demo ? "Demo diary" : "Private diary" }
}

enum Source: Codable, Equatable {
    case manual, recipe, photo, libreView, libreLinkUp, fictional
    case health(String)

    var name: String {
        switch self {
        case .manual: "Entered by you"
        case .recipe: "Saved meal"
        case .photo: "Meal photo"
        case .libreView: "LibreView"
        case .libreLinkUp: "LibreLinkUp"
        case .fictional: "Fictional"
        case .health(let name): name.isEmpty ? "Apple Health" : name
        }
    }

    var isHealth: Bool {
        if case .health = self { return true }
        return false
    }

    /// The person entered it in BetesBot: by hand, from a saved meal or from a photo.
    var isOwn: Bool { self == .manual || self == .recipe || self == .photo }
}

extension Entry {
    /// Only entries that the person added can be deleted. Imported entries come back with the next sync.
    var canDelete: Bool { source.isOwn }
}

struct Reading: Codable, Equatable, Identifiable {
    let id: String
    let time: Date
    let mmol: Double
    var source: Source = .libreView

    static func ordered(_ lhs: Reading, _ rhs: Reading) -> Bool {
        lhs.time == rhs.time ? lhs.id < rhs.id : lhs.time < rhs.time
    }
}

struct Recipe: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var name: String
    var unit: String
    var carbs: Double?
    var ingredients = ""
    var savedAmount: Double?

    var amount: Double { savedAmount ?? 1 }
    var portion: String {
        Meal(name: name, period: .other, carbs: nil, servings: amount, unit: unit).portion
    }
    var totalCarbs: Double? { carbs.map { $0 * amount } }
}

enum MealPeriod: String, Codable, CaseIterable, Identifiable {
    case breakfast = "Breakfast", lunch = "Lunch", dinner = "Dinner", snack = "Snack", other = "Other"
    var id: String { rawValue }

    static func suggested(at date: Date) -> Self {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<11: .breakfast
        case 11..<15: .lunch
        case 17..<22: .dinner
        default: .snack
        }
    }
}

enum MealTiming: String, Codable {
    /// An import's timestamp may be the save time. Never use it to infer the order of events.
    case recorded, confirmed, unknown
}

struct Meal: Codable, Equatable {
    var name: String
    var period: MealPeriod
    var carbs: Double?
    var recipeID: String?
    var servings = 1.0
    var unit = "serving"
    var timing = MealTiming.confirmed
    var nutritionID: String?
    var hasDemoPhoto = false

    var portion: String {
        "\(servings.compact) \(unit)" + (servings == 1 || unit == "g" || unit == "ml" || unit.hasSuffix("s") ? "" : "s")
    }
}

struct Workout: Codable, Equatable {
    var name: String
    var minutes: Int
}

struct Injection: Codable, Equatable {
    var name: String
    var units: Double
}

enum Details: Codable, Equatable {
    case meal(Meal)
    case workout(Workout)
    case injection(Injection)
    case glucose(Double)
    case dailyTotal(Double)

    var title: String {
        switch self {
        case .meal(let value): value.name
        case .workout(let value): value.name
        case .injection(let value): value.name
        case .glucose: "Glucose reading"
        case .dailyTotal: "Daily carbohydrates"
        }
    }
}

struct Record: Codable, Equatable {
    var time: Date
    var details: Details
    var note = ""
}

struct Revision: Codable, Equatable {
    let previous: Record
    let changedAt: Date
}

struct Entry: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    let source: Source
    // Keep the diary ID stable when Health replaces a sample with a new UUID.
    var healthReference: HealthReference?
    var value: Record
    private(set) var history = [Revision]()

    init(id: String = UUID().uuidString, source: Source, time: Date, details: Details, note: String = "") {
        self.id = id
        self.source = source
        value = Record(time: time, details: details, note: note)
    }

    var time: Date { value.time }
    var details: Details { value.details }
    var original: Record { history.first?.previous ?? value }
    var meal: Meal? {
        guard case .meal(let meal) = details else { return nil }
        return meal
    }
    var workoutEnd: Date? {
        guard case .workout(let workout) = details else { return nil }
        return time.offset(minutes: workout.minutes)
    }

    mutating func correct(to replacement: Record, now: Date = .now) {
        guard replacement != value else { return }
        history.append(Revision(previous: value, changedAt: now))
        value = replacement
    }
}

extension Date {
    func offset(minutes: Int) -> Date { addingTimeInterval(Double(minutes) * 60) }

    func shifted(days: Int, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: days, to: self) ?? self
    }

    func at(_ hour: Int, _ minute: Int = 0, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: self) ?? self
    }

    var clock: String {
        formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    var shortDay: String { formatted(.dateTime.month(.abbreviated).day()) }
    var longDay: String { formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) }
}

extension Double {
    var compact: String { formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) }
    var oneDecimal: String { formatted(.number.precision(.fractionLength(1)).grouping(.never)) }
    var change: String {
        let rounded = (self * 100).rounded() / 100
        return (rounded > 0 ? "+" : "") + rounded.formatted(.number.precision(.fractionLength(1...2)).grouping(.never))
    }
}
