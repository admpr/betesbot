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
                TopBar(showsDay: true)
                if model.presentingMonth { MonthStrip() }
                if model.livePreview && Calendar.current.isDateInToday(model.day) {
                    LiveTraceCard()
                    Label("Fictional diary", systemImage: "play.circle.fill")
                        .font(.rounded(.subheadline, .semibold)).foregroundStyle(Paint.dim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if isFirstVisit {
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
                            TimelineRow(entry: entry, isFirst: entry.id == entries.first?.id,
                                        isLast: entry.id == entries.last?.id, compact: compact)
                                .background {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Paint.sky.opacity(lastSaved == entry.id ? 0.9 : 0))
                                        .padding(.horizontal, -9)
                                }
                                .accessibilityFocused($focusedEntry, equals: entry.id)
                                .id(entry.id)
                        }
                    }
                    .scrollTargetLayout()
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

    private func changeDay(_ delta: Int) {
        let next = Calendar.current.startOfDay(for: model.day).shifted(days: delta)
        guard next <= max(Date.now, model.diary.demoDay ?? .now) else { return }
        if model.presentingMonth, let anchor = model.diary.demoDay, next < anchor.shifted(days: -30) { return }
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
    private var padding: CGFloat { compact ? 6 : 10 }
    private var numberSize: CGFloat { compact ? 62 : 76 }
    /// The diary column margin (see `.padding(.horizontal, 20)` in `DiaryScreen`).
    private let margin: CGFloat = 20
    /// Room at the right screen edge for the circle that marks the latest reading.
    private let dotRoom: CGFloat = 14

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
            let capHeight = UIFont.systemFont(ofSize: numberSize, weight: .semibold).capHeight
            Button { model.open(.chart) } label: {
                VStack(alignment: .leading, spacing: compact ? 8 : 13) {
                    // The reading and its source share one row. Both align on the top edge of their capitals.
                    let row = type >= .xxxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                                                : AnyLayout(HStackLayout(alignment: .capTop, spacing: 8))
                    row {
                        if conflict {
                            Text("Readings disagree at \(latest.time.clock)").font(.rounded(.headline, .bold))
                                .alignmentGuide(.capTop) { $0[.firstTextBaseline] - UIFont.preferredFont(forTextStyle: .headline).capHeight }
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Text(number)
                                    .font(.system(size: numberSize, weight: .semibold, design: .rounded)).tracking(-3)
                                    .foregroundStyle(zone?.ink ?? Paint.ink).monospacedDigit()
                                    .contentTransition(.numericText())
                                    .animation(reducedMotion ? nil : .snappy(duration: 0.24), value: latest.id)
                                if let trend = status?.trend {
                                    Image(systemName: trend.symbol).font(.system(size: compact ? 25 : 30, weight: .semibold))
                                        .foregroundStyle(zone?.ink ?? Paint.tint)
                                        .accessibilityLabel(trend.description)
                                }
                                Text("mmol/L").font(.rounded(.body, .medium)).foregroundStyle(Paint.dim)
                            }
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .alignmentGuide(.capTop) {
                                $0[.firstTextBaseline] - capHeight
                            }
                        }
                        if type < .xxxLarge { Spacer(minLength: 0) }
                        HStack(spacing: 5) {
                            // LibreLinkUp readings show their freshness in place of the plain source and time.
                            if let status {
                                Image(systemName: status.fresh ? "wave.3.right" : "drop.fill").font(.caption.weight(.semibold))
                            }
                            Text(status?.title ?? "\(model.presentingMonth ? "Fictional" : latest.source.name) · \(latest.time.clock)")
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                        }
                        .font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
                        .alignmentGuide(.capTop) { $0[.firstTextBaseline] - UIFont.preferredFont(forTextStyle: .footnote).capHeight }
                    }
                    if !conflict, let zone { ZoneLabel(zone: zone) }
                    if window.samples.count > 1 {
                        GlucosePlot(window: window, entries: entries.filter { $0.meal?.timing != .recorded },
                                    height: compact ? 100 : 139, summary: true, range: model.diary.chartRange,
                                    edgeInsets: EdgeInsets(top: 0, leading: margin, bottom: 0, trailing: margin - dotRoom))
                            // The line starts at the left screen edge and stops just before the right one.
                            .padding(.leading, -margin).padding(.trailing, dotRoom - margin)
                    }
                }
                .multilineTextAlignment(.leading)
                // No card: the readings sit directly on the page background.
                .padding(.vertical, padding).frame(maxWidth: .infinity, alignment: .leading)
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
            PromptCard(eyebrow: model.demoAI.state == .ask ? "Grok Bot" : nil,
                       title: "Did you eat before or after the gym?",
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
            PromptCard(eyebrow: model.demoAI.state == .update ? "Grok Bot" : "Gym breakfasts",
                       title: resultText(morning), action: { model.open(.investigation) })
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

/// A question from BetesBot: a chat bubble that comes from the bot avatar.
struct PromptCard: View {
    var eyebrow: String? = nil
    let title: String
    let action: () -> Void
    /// Dark text, because the bubble stays white in both themes.
    private static let ink = Color(rgb: 0x171717)
    private static let muted = Color(rgb: 0x5C5C5C)

    var body: some View {
        Button(action: action) {
            HStack(alignment: .bottom, spacing: 8) {
                BotMark(size: 40, animated: true)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let eyebrow {
                            Text(eyebrow).font(.rounded(.footnote, .bold)).foregroundStyle(Self.muted)
                        }
                        Text(title).font(.rounded(.body, .semibold))
                            .foregroundStyle(Self.ink).fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Self.muted).accessibilityHidden(true)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                // The small bottom-left corner is the tail that points to the avatar.
                // A white bubble: a slight vertical gradient from the brightest grey at the top to a darker one at the bottom.
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 5,
                                           bottomTrailingRadius: 20, topTrailingRadius: 20, style: .continuous)
                        .fill(LinearGradient(colors: [Color(rgb: 0xFFFFFF), Color(rgb: 0xDDDDDD)],
                                             startPoint: .top, endPoint: .bottom))
                        // A subtle light glow around the bubble on the dark page.
                        .shadow(color: .white.opacity(0.14), radius: 14)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(TouchStyle())
    }
}
