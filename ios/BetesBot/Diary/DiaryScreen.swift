import SwiftUI

struct DiaryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        ScrollViewReader { reader in
            content
                .task(id: model.entryToReveal) {
                    guard let id = model.entryToReveal else { return }
                    await Task.yield()
                    guard !Task.isCancelled, model.entryToReveal == id else { return }
                    withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.26)) {
                        reader.scrollTo(id, anchor: .center)
                    }
                    model.entryToReveal = nil
                }
        }
    }

    private var content: some View {
        let entries = model.diary.entries(on: model.day)
        let samples = model.diary.readings(on: model.day)
        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                TopBar(title: title, dateButton: true)
                DayStrip().padding(.horizontal, -5)
                GlucoseCard(samples: samples, entries: entries)
                if model.diary.breakfastReminder != nil { BreakfastPrompt() }
                if model.diary.reminderMeal != nil {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        if let check = model.diary.pendingCheck(now: context.date) {
                            PromptCard(eyebrow: "Diary check-in", title: "Anything to record for \(check.meal?.period.rawValue.lowercased() ?? "this meal")?") {
                                model.open(.check(check.id))
                            }
                        }
                    }
                }
                if let meal = entries.first(where: { model.diary.possibleMatch(for: $0) != nil }),
                   let nutrition = model.diary.possibleMatch(for: meal) {
                    PromptCard(eyebrow: "Possible match", title: "Are these two entries the same meal?") {
                        model.open(.match(meal.id, nutrition.id))
                    }
                }
                DiaryPrompt()
                SectionHeading("Timeline") {
                    Button { model.open(.add) } label: {
                        Label("Log", systemImage: "plus").labelStyle(.titleAndIcon)
                            .frame(minWidth: 48, minHeight: 44).padding(.vertical, -8)
                    }
                    .buttonStyle(TouchStyle())
                    .accessibilityLabel("Log an entry")
                }
                .padding(.top, 1)
                .padding(.bottom, -6)
                if entries.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No entries for this day").font(.rounded(.headline))
                        Text("Log a meal or workout to see it alongside your readings.")
                            .font(.subheadline).foregroundStyle(Paint.dim)
                        Button("Add an entry") { model.open(.add) }.buttonStyle(ActionStyle(secondary: true)).padding(.top, 8)
                    }
                    .surface()
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { entry in
                            if entry.id != entries.first?.id { Hairline().padding(.leading, 60) }
                            EntryRow(entry: entry).id(entry.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                    .background(Paint.paper, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 106)
        }
        .accessibilityIdentifier("diaryScroll")
    }

    private var title: String {
        if Calendar.current.isDateInToday(model.day) { return "Today" }
        if Calendar.current.isDateInYesterday(model.day) { return "Yesterday" }
        return model.day.shortDay
    }
}

struct GlucoseCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    let samples: [Reading]
    let entries: [Entry]
    @State private var hours = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let last = samples.last {
                let window = TraceWindow(day: model.day, samples: samples, hours: hours)
                let stacked = type >= .xxxLarge
                let header = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                                     : AnyLayout(HStackLayout(spacing: 6))
                header {
                    HStack(spacing: 6) {
                        Image(systemName: "drop.fill").font(.footnote).foregroundStyle(Paint.blue)
                        Text("Glucose").font(.rounded(.subheadline, .bold))
                    }
                    if !stacked { Spacer(minLength: 4) }
                    Button { model.open(.chart) } label: {
                        HStack(spacing: 6) {
                            Text("\(last.source.name) · \(last.time.clock)")
                                .font(.rounded(.footnote, .medium)).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(Paint.dim)
                        .frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(TouchStyle()).padding(.vertical, stacked ? -4 : -11)
                    .accessibilityLabel("Open readings. Last recorded at \(last.time.clock) by \(last.source.name).")
                    .accessibilityIdentifier("openChart")
                }
                if window.conflicts.contains(last.time) {
                    Text("Readings disagree at \(last.time.clock)").font(.rounded(.headline, .bold))
                    timeControl
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: 8) {
                            readout(last)
                            Spacer(minLength: 4)
                            timeControl
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            readout(last)
                            timeControl
                        }
                    }
                }
                Button { model.open(.chart) } label: {
                    GlucosePlot(window: window, entries: entries, height: 124)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Open all readings for this day")
                .accessibilityIdentifier("glucoseChart")
            } else {
                HStack {
                    Label("Glucose", systemImage: "drop.fill")
                        .font(.rounded(.headline)).foregroundStyle(Paint.ink)
                    Spacer()
                    Text("No readings").font(.footnote).foregroundStyle(Paint.dim)
                }
                Text(emptyMessage).font(.subheadline).foregroundStyle(Paint.dim)
                if !model.isDemo {
                    Button("Connect data sources") { model.open(.sources) }.buttonStyle(ActionStyle(secondary: true))
                }
            }
        }
        .surface(radius: 26, padding: 18)
    }

    private func readout(_ reading: Reading) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(reading.mmol.oneDecimal)
                .font(.system(size: 46, weight: .semibold, design: .rounded)).tracking(-2)
                .monospacedDigit()
            Text("mmol/L").font(.rounded(.subheadline, .medium)).foregroundStyle(Paint.dim)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last recorded glucose \(reading.mmol.oneDecimal) millimoles per liter at \(reading.time.clock)")
    }

    private var timeControl: some View {
        HStack(spacing: 2) {
            ForEach([3, 6, 12, 24], id: \.self) { span in
                Button {
                    withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.18)) { hours = span }
                } label: {
                    Text("\(span)h").font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(hours == span ? Paint.tint : Paint.dim)
                        .frame(width: 34, height: 28)
                        .background {
                            if hours == span {
                                Capsule().fill(Paint.paper).shadow(color: Paint.shadow.opacity(0.1), radius: 3, y: 1)
                            }
                        }
                        .padding(.vertical, 7).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(span) hours")
                .accessibilityAddTraits(hours == span ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .background(Capsule().fill(Paint.inset).padding(.vertical, 4))
        .fixedSize()
        .sensoryFeedback(.selection, trigger: hours)
    }

    private var emptyMessage: String {
        guard let last = model.diary.glucose.latest else {
            return "Your history will appear here after you add a reading or import a LibreView file."
        }
        return "There’s no history for this day. The last reading was on \(last.time.shortDay) at \(last.time.clock)."
    }
}

struct DiaryPrompt: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let diary = model.diary
        if let pending = diary.pendingMorning, Calendar.current.isDate(pending.time, inSameDayAs: model.day) {
            PromptCard(eyebrow: "Breakfast check-in", title: "Did you eat before or after the gym?",
                       action: { model.openTiming(pending.id) })
                .accessibilityIdentifier("breakfastCheck")
        } else if model.isDemo, let day = diary.demoDay, Calendar.current.isDate(day, inSameDayAs: model.day),
                  diary.entry(DemoDiary.photoID) == nil || diary.entry(DemoDiary.workoutID) == nil || !diary.hasDemoTrace {
            let step = DemoStep(diary)
            if step != .link {
                PromptCard(eyebrow: "Breakfast demo", title: step.prompt,
                           action: { model.open(step == .photo ? .photo : .demo) })
                    .accessibilityIdentifier("demoPrompt")
            }
        } else if let watch = diary.watch, watch.status == .active,
                  let morning = diary.comparison.mornings.first(where: { Calendar.current.isDate($0.time, inSameDayAs: model.day) }),
                  morning.outcome != .timeUnknown {
            PromptCard(eyebrow: "Gym breakfasts", title: resultText(morning), action: { model.open(.investigation) })
        }
    }

    private func resultText(_ morning: Morning) -> String {
        switch morning.outcome {
        case .workoutFirst, .breakfastFirst:
            if let a = model.diary.comparison.first, let b = model.diary.comparison.second, abs(a - b) < 0.001 {
                return "With this breakfast, the two medians match."
            }
            return "Two hours after breakfast: \(morning.change?.change ?? "—") mmol/L."
        case .timeUnknown: return "Breakfast saved. I left it out of the comparison."
        case .missingReadings: return "Waiting for more glucose readings."
        case .differentPortion: return "This portion is different from your usual one."
        case .noWorkout: return "No morning workout recorded."
        default: return "This morning is outside the comparison."
        }
    }
}

struct PromptCard: View {
    let eyebrow: String
    let title: String
    var subject: Entry?
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if !type.isAccessibilitySize {
                    if let subject {
                        if subject.meal?.hasDemoPhoto == true {
                            Image("Oats").resizable().scaledToFill().frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .accessibilityHidden(true)
                        } else {
                            TileIcon(symbol: "fork.knife", color: Paint.orange, background: Paint.apricot)
                        }
                    } else {
                        BotMark(size: 54, animated: true).padding(.leading, -3)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(eyebrow).font(.rounded(.footnote, .bold)).foregroundStyle(Paint.tint)
                    Text(title).font(.rounded(.body, .bold)).tracking(-0.25)
                        .foregroundStyle(Paint.ink).fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").font(.system(size: 15, weight: .bold))
                    .frame(width: 32, height: 32).foregroundStyle(Paint.tint)
                    .background(Paint.paper.opacity(0.82), in: Circle()).accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(LinearGradient(colors: [Paint.mist, Paint.sky, Paint.lilac.opacity(0.77)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .contentShape(.rect)
        }
        .buttonStyle(TouchStyle())
    }
}
