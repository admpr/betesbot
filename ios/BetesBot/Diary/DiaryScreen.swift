import SwiftUI

struct DiaryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.dynamicTypeSize) private var type
    @State private var position = ScrollPosition(idType: String.self)
    @State private var lastSaved: String?
    @AccessibilityFocusState private var focusedEntry: String?

    var body: some View {
        GeometryReader { proxy in
            diary(compact: proxy.size.height < 625 && type <= .large)
        }
    }

    private func diary(compact: Bool) -> some View {
        let entries = model.diary.entries(on: model.day)
        let samples = model.diary.readings(on: model.day)
        let isFirstVisit = !model.isDemo && model.diary.entries.isEmpty && model.diary.sensor.isEmpty && model.diary.linkedKey == nil
        let following = model.diary.linkedKey != nil && Calendar.current.isDateInToday(model.day)
        let waitingForDemoTrace = model.diary.demoDay.map {
            Calendar.current.isDate(model.day, inSameDayAs: $0) && !model.diary.hasDemoTrace
        } ?? false
        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: compact ? 10 : 14) {
                TopBar(title: title, dateButton: true)
                if isFirstVisit {
                    PrivateDiaryWelcome(compact: compact)
                } else if following && samples.isEmpty {
                    LibreAttention()
                } else if !waitingForDemoTrace || !samples.isEmpty {
                    GlucoseCard(samples: samples, entries: entries, compact: compact)
                    if following && model.libre.issue != nil { LibreAttention() }
                }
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
                if entries.isEmpty && !isFirstVisit && !waitingForDemoTrace && !following {
                    Label("No entries for this day", systemImage: "book.pages")
                        .font(.rounded(.subheadline, .medium)).foregroundStyle(Paint.dim)
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                } else if !entries.isEmpty {
                    // This is a single day's log. Register every row before revealing a new record.
                    VStack(spacing: 0) {
                        ForEach(entries) { entry in
                            EntryRow(entry: entry, showsSource: false, compact: compact)
                                .background {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Paint.sky.opacity(lastSaved == entry.id ? 0.9 : 0))
                                        .padding(.horizontal, -9)
                                }
                                .accessibilityFocused($focusedEntry, equals: entry.id)
                                .overlay(alignment: .top) {
                                    if entry.id != entries.first?.id { Hairline().padding(.leading, 60) }
                                }
                                .id(entry.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                    .background(Paint.paper, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, compact ? 6 : 16)
            .contentShape(.rect)
            .gesture(DaySwipe(changeDay: changeDay))
        }
        .scrollPosition($position)
        .accessibilityScrollAction { edge in
            if edge == .leading { changeDay(-1) }
            if edge == .trailing { changeDay(1) }
        }
        .sensoryFeedback(.selection, trigger: model.day)
        .onChange(of: model.entryToReveal, initial: true) { _, id in
            guard let id else { return }
            lastSaved = id
            focusedEntry = id
            withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.26)) {
                if entries.last?.id == id || (entries.count <= 3 && !entries.isEmpty) {
                    position.scrollTo(edge: .bottom)
                } else {
                    position.scrollTo(id: id, anchor: .center)
                }
            }
            model.entryToReveal = nil
        }
        .sensoryFeedback(.success, trigger: lastSaved) { _, value in value != nil }
        .task(id: lastSaved) {
            guard lastSaved != nil else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            withAnimation(reducedMotion ? nil : .easeOut(duration: 0.32)) { lastSaved = nil }
        }
        .accessibilityIdentifier("diaryScroll")
    }

    private var title: String {
        if Calendar.current.isDateInToday(model.day) { return "Today" }
        if Calendar.current.isDateInYesterday(model.day) { return "Yesterday" }
        return model.day.shortDay
    }

    private func changeDay(_ delta: Int) {
        let next = Calendar.current.startOfDay(for: model.day).shifted(days: delta)
        guard next <= max(Date.now, model.diary.demoDay ?? .now) else { return }
        withAnimation(reducedMotion ? nil : .snappy(duration: 0.26)) {
            position.scrollTo(edge: .top)
            model.day = next
        }
    }
}

/// Fail early on vertical motion so that the diary keeps its native scroll behavior.
private struct DaySwipe: UIGestureRecognizerRepresentable {
    let changeDay: (Int) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > 2 * abs(velocity.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        guard pan.state == .ended else { return }
        let drag = pan.translation(in: pan.view)
        guard abs(drag.x) > max(60, 2 * abs(drag.y)) else { return }
        changeDay(drag.x > 0 ? -1 : 1)
    }
}

struct GlucoseCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    let samples: [Reading]
    let entries: [Entry]
    let compact: Bool

    var body: some View {
        if samples.last?.source == .libreLinkUp && model.diary.linkedKey != nil {
            TimelineView(.periodic(from: .now, by: 10)) { tick in
                contents(now: tick.date)
            }
        } else {
            contents(now: .now)
        }
    }

    @ViewBuilder private func contents(now: Date) -> some View {
        if let latest = samples.last {
            let window = TraceWindow(day: model.day, samples: samples, hours: 6)
            let conflict = window.conflicts.contains(latest.time)
            let status = latest.source == .libreLinkUp
                ? LibrePresentation(latest, feed: model.libre, now: now,
                                    connected: model.diary.linkedKey != nil, conflict: conflict) : nil
            let zone = conflict || status?.fresh == false ? nil : model.diary.zone(for: latest)
            let number = latest.displayValue(in: model.diary.chartRange)
            Button { model.open(.chart) } label: {
                VStack(alignment: .leading, spacing: compact ? 8 : 13) {
                    let header = type >= .xxxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                                                   : AnyLayout(HStackLayout(spacing: 8))
                    header {
                        Label(status == nil ? "Glucose" : "LibreLinkUp",
                              systemImage: status?.fresh == true ? "wave.3.right" : "drop.fill")
                            .font(.rounded(.subheadline, .bold)).foregroundStyle(Paint.ink, zone?.ink ?? Paint.blue)
                        if type < .xxxLarge { Spacer(minLength: 0) }
                        HStack(spacing: 5) {
                            Text(status?.title ?? "\(latest.source.name) · \(latest.time.clock)")
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                        }.font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
                    }
                    if conflict {
                        Text("Readings disagree at \(latest.time.clock)").font(.rounded(.headline, .bold))
                    } else {
                        let stack = type >= .xxLarge || number.count > 4 || (status?.trend != nil && zone != nil)
                        let values = stack ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                           : AnyLayout(HStackLayout(alignment: .center, spacing: 9))
                        values {
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Text(number)
                                    .font(.system(size: compact ? 48 : 55, weight: .semibold, design: .rounded)).tracking(-2.5)
                                    .foregroundStyle(zone?.ink ?? Paint.ink).monospacedDigit()
                                    .contentTransition(.numericText())
                                    .animation(reducedMotion ? nil : .snappy(duration: 0.24), value: latest.id)
                                if let trend = status?.trend {
                                    Image(systemName: trend.symbol).font(.system(size: compact ? 25 : 30, weight: .semibold))
                                        .foregroundStyle(zone?.ink ?? Paint.tint)
                                        .accessibilityLabel(trend.description)
                                }
                                Text("mmol/L").font(.rounded(.body, .medium)).foregroundStyle(Paint.dim)
                            }.lineLimit(1).minimumScaleFactor(0.65)
                            if let zone {
                                if !stack { Spacer(minLength: 0) }
                                ZoneLabel(zone: zone)
                            }
                        }
                    }
                    if window.samples.count > 1 {
                        GlucosePlot(window: window, entries: entries.filter { $0.meal?.timing != .recorded },
                                    height: compact ? 100 : 139, summary: true, range: model.diary.chartRange)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(compact ? 15 : 19).frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Paint.paper)
                    if let zone {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(LinearGradient(colors: [zone.wash.opacity(0.52), .clear],
                                                 startPoint: .topLeading, endPoint: .center))
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(TouchStyle())
            .accessibilityLabel(conflict ? "Readings disagree at \(latest.time.clock)" :
                "Glucose \(number) millimoles per liter. \(zone?.title ?? "") \(latest.source.name) at \(latest.time.clock). \(status?.title ?? "") \(status?.trend?.description ?? "")")
            .accessibilityHint("Show readings and time intervals")
            .accessibilityIdentifier("openChart")
        } else {
            VStack(alignment: .leading, spacing: 11) {
                Label("Glucose", systemImage: "drop.fill").font(.rounded(.headline))
                    .foregroundStyle(Paint.ink, Paint.blue)
                if let latest = model.diary.glucose.latest {
                    Text("No readings for this day.").font(.subheadline).foregroundStyle(Paint.dim)
                    Button("Latest reading · \(latest.time.shortDay)") {
                        model.day = latest.time
                    }
                    .buttonStyle(ActionStyle(secondary: true))
                    .accessibilityIdentifier("latestReading")
                } else if !model.isDemo {
                    Button("Import history") { model.open(.sources) }.buttonStyle(ActionStyle(secondary: true))
                }
            }.surface()
        }
    }

}

struct DiaryPrompt: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let diary = model.diary
        if let pending = diary.pendingMorning, Calendar.current.isDate(pending.time, inSameDayAs: model.day) {
            PromptCard(title: "Did you eat before or after the gym?",
                       action: { model.openTiming(pending.id) })
                .accessibilityIdentifier("breakfastCheck")
        } else if model.isDemo, let day = diary.demoDay, Calendar.current.isDate(day, inSameDayAs: model.day),
                  diary.entry(DemoDiary.photoID) == nil || diary.entry(DemoDiary.workoutID) == nil || !diary.hasDemoTrace {
            let step = DemoStep(diary)
            if step == .photo {
                DemoBreakfastPhoto { step.advance(in: model) }
                    .accessibilityIdentifier("demoPrompt")
            } else if step != .link {
                PromptCard(title: step.actionTitle) { step.advance(in: model) }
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
                return "Both medians are \(a.change) mmol/L."
            }
            return "\(morning.change?.change ?? "—") mmol/L in two hours."
        case .timeUnknown: return "Breakfast saved. I left it out of the comparison."
        case .missingReadings: return "Waiting for more glucose readings."
        case .differentPortion: return "This portion is different from your usual one."
        case .noWorkout: return "No morning workout recorded."
        default: return "This morning is outside the comparison."
        }
    }
}

private struct DemoBreakfastPhoto: View {
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                GeometryReader { proxy in
                    Image("Oats").resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
                .frame(height: type.isAccessibilitySize ? 142 : 238)
                HStack(spacing: 10) {
                    Image(systemName: "camera.fill").foregroundStyle(Paint.tint)
                    Text(DemoStep.photo.actionTitle).font(.rounded(.body, .bold))
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Forward()
                }.padding(18)
            }
            .background(Paint.paper)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(TouchStyle())
        .accessibilityLabel("Review breakfast photo, two jars of oats")
    }
}

struct PromptCard: View {
    var eyebrow: String? = nil
    let title: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if !type.isAccessibilitySize {
                    BotMark(size: 54, animated: true).padding(.leading, -3)
                }
                VStack(alignment: .leading, spacing: 6) {
                    if let eyebrow {
                        Text(eyebrow).font(.rounded(.footnote, .bold)).foregroundStyle(Paint.tint)
                    }
                    Text(title).font(.rounded(.body, .bold)).tracking(-0.25)
                        .foregroundStyle(Paint.ink).fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold))
                    .frame(width: 18, height: 32).foregroundStyle(Paint.tint).accessibilityHidden(true)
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
