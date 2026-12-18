import SwiftUI

struct BreakfastReminderScreen: View {
    @Environment(AppModel.self) private var model
    @State private var clock = Date.now.at(8)
    @State private var requesting = false
    @State private var problem: String?
    @State private var inAppOnly = false

    var body: some View {
        SheetBody {
            if !model.isDemo, let watch = model.diary.watch, watch.status == .active {
                VStack(alignment: .leading, spacing: 10) {
                    TileIcon(symbol: "sunrise.fill", color: Paint.orange, background: Paint.apricot, size: 52)
                    Text("Catch the start of breakfast").font(.rounded(.title, .bold)).tracking(-0.6)
                    Text("A one-time reminder can help you record when you start eating. You’ll always review the meal before saving it.")
                        .foregroundStyle(Paint.dim)
                }
                if let reminder = model.diary.breakfastReminder, model.diary.hasBreakfastReminder() {
                    InputCard {
                        Label("Reminder set", systemImage: "bell.badge").font(.rounded(.headline, .bold))
                        Text("\(reminder.due.longDay) · \(reminder.due.clock)").foregroundStyle(Paint.dim)
                        if inAppOnly {
                            Footnote("Notifications are off. The reminder will appear in your diary tomorrow morning.", icon: "bell.slash")
                        }
                    }
                    Button("Cancel breakfast reminder") {
                        if model.change(nil, { $0.breakfastReminder = nil }) { model.back() }
                    }.buttonStyle(ActionStyle(secondary: true))
                } else {
                    InputCard("Tomorrow morning") {
                        DatePicker("Remind me at", selection: $clock, displayedComponents: .hourAndMinute)
                            .font(.rounded(.body))
                        Hairline()
                        Text(model.diary.watchDescription).font(.subheadline).foregroundStyle(Paint.dim)
                    }
                    if let problem { Footnote(problem, icon: "exclamationmark.circle") }
                    Button(requesting ? "Checking notifications…" : "Remind me tomorrow") {
                        request(for: watch.id)
                    }.buttonStyle(ActionStyle()).disabled(requesting)
                    if model.diary.shouldOfferBreakfastReminder() {
                        Button("Skip this week") {
                            if model.change(nil, { $0.nextReminderOffer = Date.now.shifted(days: 7) }) { model.back() }
                        }.buttonStyle(ActionStyle(secondary: true))
                    }
                }
                Footnote("The notification won’t mention food or health data. Logging breakfast, pausing or stopping this question cancels it.", icon: "lock")
            } else {
                ContentUnavailableView("No active question", systemImage: "pause.circle")
            }
        }
        .sheetTitle("Breakfast reminder")
    }

    private func request(for id: UUID) {
        guard !model.isDemo, !requesting else { return }
        guard Calendar.current.component(.hour, from: clock) < 12 else {
            problem = "Choose a time before noon."
            return
        }
        requesting = true
        problem = nil
        let requested = clock
        Task {
            let granted = await model.requestNotificationAccess()
            requesting = false
            guard !model.isDemo, model.diary.watch?.id == id else { return }
            inAppOnly = !granted
            var scheduled = false
            guard model.change(nil, { scheduled = $0.scheduleBreakfastReminder(at: requested, for: id) }) else { return }
            if !scheduled { problem = "Choose another morning time and try again." }
        }
    }
}

struct BreakfastPrompt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if model.diary.breakfastReminderDue(now: context.date), let watch = model.diary.watch {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Starting breakfast?", systemImage: "sunrise.fill")
                        .font(.rounded(.headline, .bold))
                    Text("Review your usual portion and record the time you start eating.")
                        .font(.subheadline).foregroundStyle(Paint.dim)
                    Button("Review breakfast") {
                        guard model.diary.breakfastReminderDue() else { return }
                        model.open(.markBreakfast(watch.recipeID, watch.servings))
                    }.buttonStyle(ActionStyle())
                    Button("Skip today") { model.change { $0.breakfastReminder = nil } }
                        .buttonStyle(ActionStyle(secondary: true))
                }.surface()
            }
        }
    }
}
