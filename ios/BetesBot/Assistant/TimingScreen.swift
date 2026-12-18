import SwiftUI

struct TimingScreen: View {
    private enum Answer: Equatable { case before, after, custom, unknown }
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    let request: TimingRequest
    var proposal: MealTimeProposal?
    private var id: String { request.id }
    @State private var revision: TimingRequest?
    @State private var loaded = false
    @State private var choice: Answer?
    @State private var customTime = Date()
    @State private var committed = false
    @State private var previous: Comparison?
    @State private var reply = ""
    @State private var clarification: String?
    @FocusState private var typing: Bool

    private var morning: Morning? { model.diary.comparison.mornings.first { $0.id == id } }

    var body: some View {
        Group {
            if let morning, let entry = model.diary.entry(id), let workout = morning.workout,
               let finish = workout.workoutEnd, model.diary.watch?.status == .active {
                if committed {
                    result(morning: morning)
                } else if model.diary.canAnswer(revision ?? request) {
                    editor(entry: entry, workout: workout, finish: finish)
                } else {
                    ContentUnavailableView("Check-in closed", systemImage: "checkmark.circle",
                                           description: Text("This breakfast has already been reviewed or the question has changed."))
                        .pageBackground()
                }
            } else {
                ContentUnavailableView("Check-in closed", systemImage: "checkmark.circle",
                                       description: Text("This question is no longer active. You can still edit the meal in your diary."))
                    .pageBackground()
            }
        }
        .sheetTitle(committed ? "Comparison updated" : "Breakfast check-in")
        .onAppear {
            if !loaded {
                loaded = true
                customTime = morning?.time ?? model.day.at(8)
                if let proposal, let workout = morning?.workout, let finish = workout.workoutEnd {
                    use(proposal, start: workout.time, finish: finish)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: choice)
        .sensoryFeedback(.success, trigger: committed) { _, value in value }
    }

    private func selectedTime(workout: Entry, finish: Date) -> Date? {
        switch choice {
        case .before: workout.time.offset(minutes: -15)
        case .after: finish.offset(minutes: 20)
        case .custom: customTime
        case .unknown, nil: nil
        }
    }

    private func editor(entry: Entry, workout: Entry, finish: Date) -> some View {
        let start = workout.time
        let time = selectedTime(workout: workout, finish: finish)
        let valid = time.map { Calendar.current.isDate($0, inSameDayAs: entry.time) && (model.isDemo || $0 <= .now) } ?? true
        let before = start.offset(minutes: -15)
        let after = finish.offset(minutes: 20)
        return SheetBody {
            VStack(alignment: .leading, spacing: 7) {
                Text(proposal != nil && revision == nil ? "Review your answer" : "When did you start eating?")
                    .font(.rounded(.title, .bold)).tracking(-0.7)
                Text("\(entry.details.title) · Saved at \(entry.original.time.clock)")
                    .font(.body).foregroundStyle(Paint.dim).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 2)
            BreakfastTimeline(start: start, finish: finish, saved: entry.original.time,
                              proposed: time, unknown: choice == .unknown)
            VStack(spacing: 10) {
                option(.before, title: "15 min before training", value: before.clock, icon: "arrow.left",
                       id: "beforeTraining")
                option(.after, title: "20 min after training", value: after.clock, icon: "arrow.right",
                       id: "afterTraining")
                option(.custom, title: "A different time", value: choice == .custom ? customTime.clock : nil,
                       icon: "clock", id: "otherTime")
                if choice == .custom {
                    DatePicker("Breakfast started", selection: $customTime, displayedComponents: .hourAndMinute)
                        .font(.rounded(.subheadline)).padding(.horizontal, 14)
                        .datePickerStyle(.compact)
                }
                option(.unknown, title: "I can’t remember", value: nil, icon: "questionmark", id: "unknownTime")
            }
            if choice == nil || typing || !reply.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: "text.bubble").foregroundStyle(Paint.dim)
                        TextField("Or type when you ate", text: $reply, axis: .vertical)
                            .focused($typing).lineLimit(1...4).submitLabel(.done)
                            .accessibilityIdentifier("timeReply")
                        Button {
                            typing = false
                            parseReply(entry: entry, start: start, finish: finish)
                        } label: {
                            Image(systemName: "arrow.up.circle.fill").font(.title2)
                                .frame(width: 38, height: 38)
                        }
                        .disabled(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Review typed time").accessibilityIdentifier("parseTime")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Paint.paper, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                    if let clarification { Text(clarification).font(.footnote).foregroundStyle(Paint.dim) }
                }
            }
            if let time {
                Footnote(windowDescription(time, start, finish), icon: "clock")
            } else if choice == .unknown {
                Footnote("I’ll keep the meal, leave it out of this comparison and stop asking about it.", icon: "checkmark.circle")
            } else {
                Footnote("I’ll use the time you ate to compare two hours of readings. The original save time stays in your diary.", icon: "clock")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !typing {
                Button(choice == .unknown ? "Keep time unknown" : time.map { "Confirm \($0.clock)" } ?? "Confirm time") {
                    confirm(time)
                }
                .buttonStyle(ActionStyle()).disabled(choice == nil || !valid)
                .accessibilityIdentifier("confirmTime")
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(Paint.canvas)
            }
        }
    }

    private func option(_ answer: Answer, title: String, value: String?, icon: String, id: String) -> some View {
        Button {
            typing = false
            reply = ""
            clarification = nil
            withAnimation(reducedMotion ? nil : .snappy(duration: 0.22)) { choice = answer }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.subheadline.weight(.semibold))
                    .frame(width: 24).foregroundStyle(choice == answer ? Paint.tint : Paint.dim)
                Text(title).font(.rounded(.body, .semibold)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let value { Text(value).font(.rounded(.subheadline, .medium)).foregroundStyle(Paint.dim).monospacedDigit() }
                Image(systemName: choice == answer ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(choice == answer ? Paint.tint : Paint.faint.opacity(0.65))
            }
            .padding(.horizontal, 15).padding(.vertical, 12).frame(minHeight: 56)
            .background(choice == answer ? Paint.sky : Paint.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(choice == answer ? Paint.blue : .clear, lineWidth: 1.5))
            .contentShape(.rect)
        }
        .buttonStyle(TouchStyle())
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(choice == answer ? .isSelected : [])
    }

    private func parseReply(entry: Entry, start: Date, finish: Date) {
        clarification = nil
        guard let proposal = model.diary.proposal(for: revision ?? request, reply: MealTimeLanguage.parse(reply)) else {
            choice = nil
            clarification = "Enter one time on \(entry.time.shortDay), like 07:45, or choose an option above."
            return
        }
        use(proposal, start: start, finish: finish)
    }

    private func use(_ proposal: MealTimeProposal, start: Date, finish: Date) {
        reply = ""
        guard case .at(let proposed) = proposal else { choice = .unknown; return }
        customTime = proposed
        choice = proposed == start.offset(minutes: -15) ? .before :
            proposed == finish.offset(minutes: 20) ? .after : .custom
    }

    private func windowDescription(_ date: Date, _ start: Date, _ end: Date) -> String {
        guard Calendar.current.isDate(date, inSameDayAs: start) else {
            return "This falls on a different day. Choose a time on \(start.shortDay)."
        }
        if !model.isDemo && date > .now { return "Choose a time in the past." }
        if date >= start && date < end { return "During training. This morning will be left out." }
        if Calendar.current.component(.hour, from: date) >= 12 {
            return "This time is after the morning window. I’ll save the time and leave this meal out."
        }
        guard model.diary.readings(on: date).window(at: date) != nil else {
            return "I’ll save the time and wait for enough readings to compare this morning."
        }
        return "I’ll compare the readings near \(date.clock) and \(date.offset(minutes: 120).clock). The original save time stays in your diary."
    }

    private func confirm(_ time: Date?) {
        previous = model.diary.comparison
        let reason = time.map { "Breakfast was confirmed at \($0.clock)." } ?? "The meal time was left unknown."
        var accepted = false
        let saved = model.change(reason) { diary in
            accepted = diary.answer(revision ?? request, time: time)
        }
        if accepted && saved {
            withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.26)) { committed = true }
        } else if !accepted {
            model.error = "This review is out of date. Open the latest breakfast from your diary."
        }
    }

    private func result(morning: Morning) -> some View {
        let report = model.diary.comparison
        let equal = report.mediansMatch
        let title: String
        if !morning.outcome.counted { title = "Meal kept, morning excluded." }
        else if equal && previous?.mediansMatch == false && previous?.first != nil && previous?.second != nil {
            title = "The difference disappeared."
        } else if equal { title = "The two medians match." }
        else if previous?.first == report.first && previous?.second == report.second { title = "The medians stayed the same." }
        else { title = "The comparison changed." }
        return SheetBody {
            VStack(alignment: .leading, spacing: 9) {
                Text(title).font(.rounded(.title, .bold)).tracking(-0.7).accessibilityIdentifier("resultTitle")
                Text(report.summary).font(.body).foregroundStyle(Paint.dim)
            }.padding(.horizontal, 2)
            ComparisonCard(report: report, previous: previous, highlight: id)
            if let first = morning.start, let last = morning.end {
                VStack(alignment: .leading, spacing: 14) {
                    Text("\(morning.time.shortDay) · \(morning.outcome.rawValue)").font(.rounded(.subheadline, .bold))
                    ReadingPair(start: first, finish: last)
                }.surface()
            } else {
                Footnote(morning.outcome == .timeUnknown ? "I won’t ask again about this breakfast." :
                    "Excluded because of \(morning.outcome.rawValue.lowercased()).", icon: "minus.circle")
            }
            if model.diary.includeComparison {
                Button { model.open(.notes) } label: {
                    Label("Review updated visit note", systemImage: "note.text")
                }.buttonStyle(ActionStyle()).accessibilityIdentifier("updatedNote")
            } else {
                Button("See all mornings") { model.open(.investigation) }.buttonStyle(ActionStyle())
            }
            Button("Change my answer") {
                revision = model.diary.timingRequest(for: id, correction: true)
                choice = nil
                withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.2)) { committed = false }
            }.buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("changeAnswer")
            Footnote("This compares recorded mornings. It can’t establish what caused a change.")
        }
    }
}
