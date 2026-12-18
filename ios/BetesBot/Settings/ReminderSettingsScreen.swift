import SwiftUI

struct ReminderSettingsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var choice = MealPeriod.breakfast
    @State private var requesting = false
    @State private var inAppOnly = false

    var body: some View {
        SheetBody {
            VStack(alignment: .leading, spacing: 10) {
                Text("A quiet log check").font(.rounded(.title, .bold))
                Text("I can check once, 15 minutes after you log a recent meal. If there’s no nearby insulin entry, I’ll ask whether you want to record anything.")
                    .foregroundStyle(Paint.dim)
            }
            InputCard("Choose a meal") {
                Picker("Meal", selection: $choice) {
                    ForEach([MealPeriod.breakfast, .lunch, .dinner, .snack]) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
                Hairline()
                let configured = model.diary.reminderMeal
                Label(configured.map { "Checks on for \($0.rawValue.lowercased())" } ?? "Checks are off",
                      systemImage: configured == nil ? "bell.slash" : "bell.badge")
                    .font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
            }
            if model.isDemo {
                Footnote("In the demo you can try this with a fictional meal. No notification will be scheduled.", icon: "play.circle")
                if let meal = model.diary.visibleEntries.first(where: { $0.meal?.period == choice && model.diary.reminderResponses[$0.id] == nil }) {
                    Button("Preview check-in") {
                        if model.change(nil, { diary in
                            diary.reminderMeal = choice
                            diary.reminderDates = [meal.id: .now]
                        }) { model.open(.check(meal.id)) }
                    }.buttonStyle(ActionStyle()).accessibilityIdentifier("previewCheck")
                } else {
                    Text("No unchecked \(choice.rawValue.lowercased()) in this diary.").font(.subheadline).foregroundStyle(Paint.dim)
                }
            } else {
                if inAppOnly { Footnote("Notifications are off. You’ll still see a check inside the diary.", icon: "bell.slash") }
                if model.diary.reminderMeal != choice || inAppOnly {
                    Button(requesting ? "Checking…" : "Enable log check") { enable() }
                        .buttonStyle(ActionStyle()).disabled(requesting)
                }
            }
            if model.diary.reminderMeal != nil {
                Button("Turn off checks") {
                    if model.change(nil, { $0.reminderMeal = nil; $0.reminderDates = [:] }) { model.back() }
                }.buttonStyle(ActionStyle(secondary: true))
            }
            Footnote("Only new meals logged within an hour qualify. Imports and corrections never start a check. A missing entry doesn’t mean an injection was missed.", icon: "lock")
        }
        .onAppear { choice = model.diary.reminderMeal ?? .breakfast }
        .sheetTitle("Diary reminders")
    }

    private func enable() {
        guard !model.isDemo else { return }
        requesting = true
        Task {
            let granted = (try? await LogNotifications.requestAccess()) == true
            guard !model.isDemo else { return }
            requesting = false
            inAppOnly = !granted
            if model.change(nil, { $0.reminderMeal = choice }) && granted { model.back() }
        }
    }
}

struct LogCheckScreen: View {
    @Environment(AppModel.self) private var model
    let id: String

    var body: some View {
        SheetBody {
            if let entry = model.diary.entry(id), let meal = entry.meal {
                let response = model.diary.reminderResponses[id]
                let injections = model.diary.entries(on: entry.time).filter {
                    if case .injection = $0.details { return true }
                    return false
                }
                VStack(alignment: .leading, spacing: 11) {
                    BotMark(size: 62)
                    if response == .unsure {
                        Text("Left unknown").font(.rounded(.title, .bold))
                        Text("I didn’t add an injection. You can review your confirmed entries below.")
                            .foregroundStyle(Paint.dim)
                    } else if model.diary.reminderDates[id] != nil {
                        Text("Anything to record?").font(.rounded(.title, .bold))
                        Text("I don’t see an insulin entry near \(meal.period.rawValue.lowercased()) on \(entry.time.shortDay). Would you like to record anything?")
                            .font(.body).foregroundStyle(Paint.dim)
                    } else {
                        Text("Check-in closed").font(.rounded(.title, .bold))
                    }
                }
                InputCard("Confirmed injections · \(entry.time.shortDay)") {
                    if injections.isEmpty {
                        Text("None recorded for this day.").foregroundStyle(Paint.dim).font(.subheadline)
                    }
                    ForEach(injections) { item in EntryRow(entry: item) }
                }
                if response == nil && model.diary.reminderDates[id] != nil {
                    Button("Record an injection I took") { model.open(.checkInjection(id)) }.buttonStyle(ActionStyle())
                    Button("Logged elsewhere") {
                        if model.change(nil, { $0.resolveCheck(id, as: .elsewhere) }) {
                            model.close()
                            model.toast("Check closed · No injection added")
                        }
                    }.buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("elsewhere")
                    Button("I’m not sure") { model.change { $0.resolveCheck(id, as: .unsure) } }
                        .buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("notSure")
                } else {
                    Button("Done") { model.close() }.buttonStyle(ActionStyle())
                }
                Footnote("This is a diary check only. It can’t tell whether you took insulin.", icon: "info.circle")
            }
        }.sheetTitle("Diary check-in")
    }
}
