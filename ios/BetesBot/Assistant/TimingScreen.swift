import SwiftUI

struct TimingScreen: View {
    private enum Answer: Equatable { case before, after, saved, custom, unknown }
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.dynamicTypeSize) private var type
    let request: TimingRequest
    var proposal: MealTimeProposal?
    var expanded: Binding<Bool> = .constant(false)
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
        .onChange(of: committed || choice == .custom, initial: true) { _, value in
            expanded.wrappedValue = value
        }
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
        case .saved: model.diary.entry(id)?.original.time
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
                Text(proposal != nil && revision == nil ? "Review your answer" : "When did you eat?")
                    .font(.rounded(.title, .bold)).tracking(-0.7)
                Text("\(entry.details.title) · Saved at \(entry.original.time.clock)")
                    .font(.body).foregroundStyle(Paint.dim).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 2)
            BreakfastTimeline(start: start, finish: finish, saved: entry.original.time,
                              proposed: time, unknown: choice == .unknown)
            VStack(spacing: 7) {
                let layout = type >= .xxLarge ? AnyLayout(VStackLayout(spacing: 10))
                                              : AnyLayout(HStackLayout(spacing: 12))
                if model.isDemo {
                    layout {
                        option(.before, title: "15 min before", value: before.clock, id: "beforeTraining")
                        option(.after, title: "20 min after", value: after.clock, id: "afterTraining")
                    }
                } else {
                    option(.saved, title: "When I logged it", value: entry.original.time.clock, id: "asSaved")
                }
                layout {
                    option(.custom, title: "Other time", id: "otherTime")
                    option(.unknown, title: "I’m not sure", id: "unknownTime")
                }
            }
            if choice == .custom {
                customEditor(entry: entry, start: start, finish: finish)
            }
            if let time, reply.trimmed.isEmpty, let context = windowDescription(time, start, finish) {
                Footnote(context, icon: "clock")
            } else if choice == .unknown {
                Footnote("I’ll keep the meal, skip this morning and stop asking.", icon: "checkmark.circle")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if choice != nil, !typing, reply.trimmed.isEmpty {
                Button(choice == .unknown ? "Keep time unknown" : time.map { "Confirm \($0.clock)" } ?? "Confirm time") {
                    confirm(time)
                }
                .buttonStyle(ActionStyle()).disabled(!valid)
                .accessibilityIdentifier("confirmTime")
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(Paint.canvas)
            }
        }
    }

    private func option(_ answer: Answer, title: String, value: String? = nil, id: String) -> some View {
        let chosen = choice == answer
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Button {
            typing = false
            reply = ""
            clarification = nil
            withAnimation(reducedMotion ? nil : .snappy(duration: 0.22)) { choice = answer }
        } label: {
            VStack(spacing: 5) {
                if let value {
                    Text(value).font(.rounded(.title, .bold)).monospacedDigit()
                        .foregroundStyle(chosen ? Paint.tint : Paint.ink)
                }
                Text(title).font(.rounded(.subheadline, value == nil ? .semibold : .medium))
                    .foregroundStyle(chosen ? Paint.tint : Paint.dim)
            }
            .padding(.horizontal, 6).padding(.vertical, value == nil ? 10 : 16)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(chosen ? Paint.sky : value == nil ? Color.clear : Paint.paper, in: shape)
            .overlay(shape.strokeBorder(chosen ? Paint.tint : .clear, lineWidth: 1.6))
            .contentShape(.rect)
        }
        .buttonStyle(TouchStyle())
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func customEditor(entry: Entry, start: Date, finish: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            DatePicker("Breakfast started", selection: $customTime, displayedComponents: .hourAndMinute)
                .font(.rounded(.subheadline)).datePickerStyle(.compact)
                .onChange(of: customTime) { _, _ in
                    reply = ""
                    clarification = nil
                }
            Hairline()
            HStack(spacing: 10) {
                TextField("Or type when you ate", text: $reply)
                    .focused($typing).submitLabel(.done).accessibilityIdentifier("timeReply")
                    .onSubmit {
                        if !reply.trimmed.isEmpty { parseReply(entry: entry, start: start, finish: finish) }
                    }
                if !reply.trimmed.isEmpty {
                    Button {
                        typing = false
                        parseReply(entry: entry, start: start, finish: finish)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.title2)
                            .foregroundStyle(Paint.tint).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Review typed time").accessibilityIdentifier("parseTime")
                }
            }.frame(minHeight: 44)
            if let clarification { Text(clarification).font(.footnote).foregroundStyle(Paint.dim) }
        }.surface()
    }

    private func parseReply(entry: Entry, start: Date, finish: Date) {
        clarification = nil
        guard let proposal = model.diary.proposal(for: revision ?? request, reply: MealTimeLanguage.parse(reply)) else {
            choice = .custom
            clarification = "Enter one time on \(entry.time.shortDay), like 07:45, or choose an option above."
            return
        }
        use(proposal, start: start, finish: finish)
    }

    private func use(_ proposal: MealTimeProposal, start: Date, finish: Date) {
        reply = ""
        guard case .at(let proposed) = proposal else { choice = .unknown; return }
        customTime = proposed
        if model.isDemo && proposed == start.offset(minutes: -15) { choice = .before }
        else if model.isDemo && proposed == finish.offset(minutes: 20) { choice = .after }
        else { choice = .custom }
    }

    private func windowDescription(_ date: Date, _ start: Date, _ end: Date) -> String? {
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
        return nil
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
            Text(title).font(.rounded(.title, .bold)).tracking(-0.7).padding(.horizontal, 2)
                .accessibilityValue(report.summary).accessibilityIdentifier("resultTitle")
            if let first = morning.start, let last = morning.end {
                MorningTrace(morning: morning, start: first, finish: last,
                             samples: model.diary.readings(on: morning.time))
            } else {
                Footnote(morning.outcome == .timeUnknown ? "I won’t ask again about this breakfast." :
                    "Excluded because of \(morning.outcome.rawValue.lowercased()).", icon: "minus.circle")
            }
            ComparisonCard(report: report, previous: previous, highlight: id)
            if model.diary.includeComparison {
                Button { model.open(.notes) } label: {
                    Label("Review visit note", systemImage: "note.text")
                }.buttonStyle(ActionStyle()).accessibilityIdentifier("updatedNote")
            } else {
                Button("See all mornings") { model.open(.investigation) }.buttonStyle(ActionStyle())
            }
            Button("Change my answer") {
                revision = model.diary.timingRequest(for: id, correction: true)
                customTime = morning.time
                choice = nil
                withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.2)) { committed = false }
            }
            .font(.rounded(.subheadline, .bold)).foregroundStyle(Paint.tint)
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            .padding(.vertical, -12).accessibilityIdentifier("changeAnswer")
            Footnote("A comparison can’t establish cause and effect.")
        }
    }
}
