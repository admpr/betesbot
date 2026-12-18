import SwiftUI

struct InsightsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let report = model.diary.comparison
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 15) {
                if let watch = model.diary.watch {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Breakfast before or after training?")
                            .font(.rounded(.title, .bold)).tracking(-0.75)
                        let header = type >= .xxxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                                      : AnyLayout(HStackLayout(spacing: 5))
                        header {
                            Text(model.diary.watchedMeal).font(.subheadline).foregroundStyle(Paint.dim)
                            if type < .xxxLarge { Spacer(minLength: 4) }
                            Button { model.open(.watch) } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: watch.status == .active ? "arrow.triangle.2.circlepath" : "pause.circle")
                                    Text(watch.status == .active ? "Following" : watch.status.rawValue.capitalized)
                                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                                }
                                .font(.rounded(.footnote, .bold)).foregroundStyle(Paint.tint)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(Paint.sky, in: Capsule()).frame(minHeight: 44)
                                .contentShape(.rect)
                            }.buttonStyle(TouchStyle()).padding(.vertical, -6)
                                .accessibilityHint("Manage this question")
                                .accessibilityIdentifier("manageWatch")
                        }
                    }
                    .padding(.horizontal, 2)
                    ComparisonCard(report: report, previous: watch.previous) { model.open(.investigation) }
                    if let pending = model.diary.pendingMorning {
                        PromptCard(eyebrow: "Breakfast · \(pending.time.shortDay)", title: "When did you start eating?") {
                            model.openTiming(pending.id)
                        }
                    } else if let latest = watch.reviews?.first, watch.status == .active {
                        Label(latest.trigger, systemImage: "clock.arrow.circlepath")
                            .font(.rounded(.subheadline, .medium)).foregroundStyle(Paint.dim)
                            .padding(.horizontal, 4)
                    }
                    if model.diary.shouldOfferBreakfastReminder() {
                        let count = model.diary.missingBreakfastTimes()
                        RowLink(icon: "sunrise.fill", title: "Mark breakfast tomorrow?",
                                detail: "The time was unclear on \(count) mornings this week. Choose a one-time reminder.",
                                color: Paint.orange, fill: Paint.apricot) {
                            model.open(.breakfastReminder)
                        }.surface(padding: 15)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 15) {
                        BotMark(size: 66)
                        Text("Does the order matter?").font(.rounded(.title2, .bold))
                        Text("Compare the change in glucose two hours after the same breakfast, before or after a morning workout.")
                            .foregroundStyle(Paint.dim)
                        Button("Choose a breakfast") { model.open(.watch) }.buttonStyle(ActionStyle())
                    }.surface()
                }
                let actions = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                actions {
                    if model.diary.watch?.reviews?.isEmpty == false {
                        shortcut("History", symbol: "clock.arrow.circlepath", color: Paint.tint, fill: Paint.sky,
                                 id: "reviewHistory", page: .reviews)
                    }
                    shortcut("Visit note", symbol: "note.text", color: Paint.violet, fill: Paint.lilac,
                             id: "visitNote", page: .notes)
                    if model.isDemo {
                        shortcut("Range", symbol: "arrow.up.and.down.text.horizontal", color: Paint.green, fill: Paint.mint,
                                 id: "rangeReview", page: .range)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 16)
        }
        .sheetTitle("Insights")
    }

    private var stacked: Bool {
        type >= .xxLarge || (!model.isDemo && model.diary.watch?.reviews?.isEmpty != false)
    }

    private func shortcut(_ label: String, symbol: String, color: Color, fill: Color, id: String, page: Page) -> some View {
        let content = stacked ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 7))
        return Button { model.open(page) } label: {
            content {
                TileIcon(symbol: symbol, color: color, background: fill, size: 37)
                Text(label).font(.rounded(stacked ? .body : .footnote, .bold)).foregroundStyle(Paint.ink)
                if stacked { Spacer(); Forward() }
            }
            .padding(.vertical, 11).padding(.horizontal, stacked ? 15 : 5)
            .frame(maxWidth: .infinity)
            .background(Paint.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(.rect)
        }.buttonStyle(TouchStyle()).accessibilityIdentifier(id)
    }
}

struct InvestigationScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let report = model.diary.comparison
        SheetBody {
            if let watch = model.diary.watch {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Breakfast & training").font(.rounded(.title, .bold)).tracking(-0.7)
                    Text(model.diary.watchDescription).foregroundStyle(Paint.dim)
                    if watch.status != .active {
                        Footnote("This question is \(watch.status.rawValue). The results below are saved from the last review.", icon: "pause.circle")
                    }
                }
                Text(report.summary).font(.rounded(.body, .semibold)).surface(Paint.sky)
                if !report.included.isEmpty {
                    SectionHeading("Included (\(report.included.count))") {
                        Text("Change · mmol/L").foregroundStyle(Paint.dim).font(.footnote)
                    }
                    MorningRows(mornings: report.included)
                }
                if !report.excluded.isEmpty {
                    SectionHeading("Left out (\(report.excluded.count))") { EmptyView() }
                    MorningRows(mornings: report.excluded)
                }
                DisclosureGroup("How the comparison works") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Only the chosen recipe and portion count. One breakfast and one morning workout must be recorded. An empty workout log doesn’t tell us it was a rest day.")
                        Text("For each meal, I subtract the starting reading from the reading two hours later. I use the nearest samples within 7½ minutes and exclude gaps longer than 20 minutes.")
                        Text("The middle change in each group is its median. For an even number of mornings I average the two middle changes. This doesn’t establish a cause.")
                    }
                    .padding(.top, 10).font(.subheadline).foregroundStyle(Paint.dim)
                }.font(.rounded(.headline)).surface()
            } else {
                ContentUnavailableView("No saved question", systemImage: "questionmark.bubble")
                Button("Choose a breakfast") { model.open(.watch) }.buttonStyle(ActionStyle())
            }
        }
        .sheetTitle("Evidence")
    }

}

extension Diary {
    var watchedMeal: String {
        guard let watch, let recipe = recipes.first(where: { $0.id == watch.recipeID }) else { return "Saved breakfast" }
        let meal = Meal(name: recipe.name, period: .breakfast, carbs: nil, servings: watch.servings, unit: recipe.unit)
        return "\(recipe.name) · \(meal.portion)"
    }

    var watchDescription: String { "\(watchedMeal) · Morning workouts" }
}

struct WatchScreen: View {
    @Environment(AppModel.self) private var model
    @State private var recipeID = ""
    @State private var portion = "1"
    private var servings: Double? { portion.diaryNumber.flatMap { $0 > 0 ? $0 : nil } }
    @State private var stopRequested = false

    var body: some View {
        SheetBody {
            Text("Do my readings look different when I eat before training?")
                .font(.rounded(.title2, .bold))
            Text("I’ll compare the two-hour changes after the same portion, with breakfast first or the workout first.")
                .foregroundStyle(Paint.dim)
            if let watch = model.diary.watch {
                VStack(alignment: .leading, spacing: 10) {
                    Label(watch.status == .active ? "Following" : watch.status.rawValue.capitalized,
                          systemImage: watch.status == .active ? "checkmark.circle.fill" : "pause.circle.fill")
                        .font(.rounded(.headline)).foregroundStyle(Paint.tint)
                    Text(model.diary.watchDescription).font(.subheadline)
                    HStack {
                        Button(watch.status == .active ? "Pause" : watch.status == .paused ? "Resume" : "Start again") {
                            setStatus(watch.status == .active ? .paused : .active)
                        }
                        .buttonStyle(ActionStyle(secondary: true))
                        .accessibilityIdentifier("toggleWatch")
                        if watch.status != .stopped {
                            Button("Stop", role: .destructive) { stopRequested = true }
                                .font(.rounded(.body, .semibold)).frame(minWidth: 75, minHeight: 44)
                                .accessibilityIdentifier("stopWatch")
                        }
                    }
                }.surface()
                if watch.status == .active && !model.isDemo {
                    RowLink(icon: "sunrise.fill", title: "Breakfast time reminder",
                            detail: model.diary.hasBreakfastReminder() ? "Scheduled once" : "Optional reminder for tomorrow",
                            color: Paint.orange, fill: Paint.apricot) {
                        model.open(.breakfastReminder)
                    }.surface(padding: 15).accessibilityIdentifier("breakfastReminder")
                }
            }
            if model.diary.recipes.isEmpty {
                Footnote("Save a meal as a recipe to follow future breakfasts.", icon: "bookmark")
                Button("Log a meal") { model.open(.meal(nil)) }.buttonStyle(ActionStyle())
            } else {
                VStack(alignment: .leading, spacing: 13) {
                    Picker("Breakfast", selection: $recipeID) {
                        if recipeID.isEmpty { Text("Select").tag("") }
                        ForEach(model.diary.recipes) { recipe in Text(recipe.name).tag(recipe.id) }
                    }.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("followRecipe")
                    .onChange(of: recipeID) { _, value in
                        let watch = model.diary.watch
                        let saved = model.diary.recipes.first { $0.id == value }?.amount
                        portion = ((watch?.recipeID == value ? watch?.servings : nil) ?? saved ?? 1).compact
                    }
                    Hairline()
                    let unit = model.diary.recipes.first { $0.id == recipeID }?.unit ?? "serving"
                    TextRow(title: "Portion", placeholder: "Amount", text: $portion, number: true,
                            suffix: unit, identifier: "followPortion")
                    if servings == nil {
                        Text("Use the amount in your meal entry, greater than zero.")
                            .font(.footnote).foregroundStyle(Paint.orange)
                    }
                }.font(.rounded(.body)).surface()
            }
            Footnote("I check again when your diary changes. Pausing freezes the comparison. Stopping closes pending requests and keeps your saved result.", icon: "lock")
        }
        .sheetTitle("Follow a question")
        .primaryAction(!model.diary.recipes.isEmpty
                       && (model.diary.watch?.recipeID != recipeID || model.diary.watch?.servings != servings)) {
            Button(model.diary.watch == nil ? "Follow this question" : "Replace saved question") {
                guard !recipeID.isEmpty, let servings else { return }
                if model.change(nil, { diary in diary.watch = BreakfastWatch(recipeID: recipeID, servings: servings) }) {
                    model.showInsights()
                }
            }.buttonStyle(ActionStyle()).disabled(recipeID.isEmpty || servings == nil)
                .accessibilityIdentifier("confirmWatch")
        }
        .onAppear {
            recipeID = model.diary.watch?.recipeID ?? model.diary.recipes.first?.id ?? ""
            portion = (model.diary.watch?.servings ?? model.diary.recipes.first?.amount ?? 1).compact
        }
        .confirmationDialog("Stop following this breakfast?", isPresented: $stopRequested, titleVisibility: .visible) {
            Button("Stop following", role: .destructive) { setStatus(.stopped) }
        } message: { Text("The result stays in Insights. Late answers can’t restart the question.") }
    }

    private func setStatus(_ status: BreakfastWatch.Status) {
        let report = model.diary.comparison
        if model.change(nil, { $0.watch?.setStatus(status, report: report) }) { model.showInsights() }
    }
}
