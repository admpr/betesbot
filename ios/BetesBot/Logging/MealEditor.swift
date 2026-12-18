import SwiftUI

struct MealEditor: View {
    @Environment(AppModel.self) private var model
    let id: String?
    var initialRecipeID: String?
    var breakfastAmount: Double?
    // Keep the entry identity when navigating back from a suggested nutrition match.
    @State private var draftID = UUID().uuidString
    @State private var name = ""
    @State private var period = MealPeriod.breakfast
    @State private var time = Date()
    @State private var timing = MealTiming.confirmed
    @State private var portion = "1"
    @State private var unit = "serving"
    @State private var carbs = ""
    @State private var note = ""
    @State private var recipeID: String?
    @State private var saveRecipe = false
    @State private var loaded = false
    @State private var error: String?

    private var original: Entry? { model.diary.entry(id ?? draftID) }
    private var selected: Recipe? { model.diary.recipes.first { $0.id == recipeID } }
    private var nutrition: Entry? { original?.meal?.nutritionID.flatMap(model.diary.entry) }

    var body: some View {
        SheetBody {
            if !model.diary.recipes.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeading("Saved meals") {
                        if selected != nil { Button("Clear") { clearRecipe() } }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(model.diary.recipes) { recipe in
                                recipeButton(recipe)
                            }
                        }.padding(.vertical, 1)
                    }
                }
            }
            InputCard("Meal details") {
                TextRow(title: "Name", placeholder: "e.g. Overnight oats", text: $name, identifier: "mealName")
                Hairline()
                HStack {
                    Text("Meal").font(.rounded(.subheadline))
                    Spacer()
                    Picker("Meal", selection: $period) {
                        ForEach(MealPeriod.allCases) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().accessibilityIdentifier("mealPeriod")
                }
                Hairline()
                HStack {
                    Text("Time").font(.rounded(.subheadline))
                    Spacer()
                    Picker("Time represents", selection: $timing) {
                        Text("Time eaten").tag(MealTiming.confirmed)
                        Text("Saved time").tag(MealTiming.recorded)
                        Text("Unknown").tag(MealTiming.unknown)
                    }.labelsHidden().accessibilityIdentifier("mealTiming")
                }
                if timing != .unknown {
                    TimeRow(label: timing == .confirmed ? "Ate at" : "Saved at", time: $time)
                } else {
                        Text("The save time stays in the diary. This meal won’t be compared.")
                        .font(.footnote).foregroundStyle(Paint.dim)
                }
            }
            InputCard("Portion") {
                HStack {
                    TextRow(title: "Amount", placeholder: "1", text: portionBinding, number: true, identifier: "mealPortion")
                    if let selected {
                        Text(selected.unit).font(.subheadline).foregroundStyle(Paint.dim)
                    } else {
                        Picker("Unit", selection: $unit) {
                            ForEach(["serving", "jar", "slice", "bowl", "cup", "g", "ml"], id: \.self) {
                                Text($0).tag($0)
                            }
                        }.labelsHidden()
                    }
                }
                Hairline()
                if let nutrition {
                    HStack {
                        Text("Total carbs").font(.rounded(.subheadline))
                        Spacer()
                        Text(nutrition.details.amount).font(.rounded(.body, .bold))
                    }
                    Footnote("From \(nutrition.source.name). Unlink this record to change the nutrition.", icon: "link")
                } else {
                    TextRow(title: "Total carbs", placeholder: "Unknown", text: $carbs,
                            number: true, suffix: "g", identifier: "mealCarbs")
                    if let selected, let grams = selected.totalCarbs {
                        Text("\(grams.compact) g carbs for \(selected.portion) in your saved meal. Changes here apply to this entry only.")
                            .font(.footnote).foregroundStyle(Paint.dim)
                    } else {
                        Text("Leave this blank if the amount is unconfirmed.").font(.footnote).foregroundStyle(Paint.dim)
                    }
                }
                if selected == nil, nutrition == nil {
                    Hairline()
                    Toggle("Save as a reusable meal", isOn: $saveRecipe).font(.rounded(.subheadline))
                        .tint(Paint.action).accessibilityIdentifier("saveRecipe")
                }
            }
            MemoField(value: $note, hint: "Anything different this time?")
            if original != nil {
                Footnote("The original entry will stay in history. This won’t change Apple Health or your saved recipe.", icon: "clock.arrow.circlepath")
            }
        }
        .onAppear { load() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            EditorFooter(title: original == nil ? "Save meal" : "Save correction", error: error, action: save)
        }
        .sheetTitle(original == nil ? "Log a meal" : "Edit meal")
    }

    private var portionBinding: Binding<String> {
        Binding(get: { portion }, set: { value in
            portion = value
            if let grams = selected?.carbs, let multiplier = value.diaryNumber, nutrition == nil, original?.source.isHealth != true {
                carbs = (grams * multiplier).compact
            }
        })
    }

    private func recipeButton(_ recipe: Recipe) -> some View {
        let active = recipeID == recipe.id
        return Button {
            name = recipe.name
            recipeID = recipe.id
            portion = recipe.amount.compact
            unit = recipe.unit
            if original?.source.isHealth != true { carbs = recipe.totalCarbs?.compact ?? "" }
            saveRecipe = false
            if recipe.id == DemoDiary.oats.id { period = .breakfast }
        } label: {
            HStack(spacing: 10) {
                if recipe.id == DemoDiary.oats.id {
                    Image("Oats").resizable().scaledToFill().frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    TileIcon(symbol: "fork.knife", color: Paint.orange, background: Paint.apricot, size: 40)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(recipe.name).font(.rounded(.subheadline, .bold))
                    Text(recipe.totalCarbs.map { "\($0.compact) g / \(recipe.portion)" } ?? "Carbs unknown")
                        .font(.footnote).foregroundStyle(Paint.dim)
                }
                if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(Paint.tint) }
            }
            .padding(12)
            .background(active ? Paint.sky : Paint.paper, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(active ? Paint.blue : .clear))
        }
        .buttonStyle(TouchStyle())
        .accessibilityIdentifier("recipe.\(recipe.id)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        time = model.logTime
        period = .suggested(at: time)
        if let recipe = model.diary.recipes.first(where: { $0.id == initialRecipeID }) {
            name = recipe.name
            recipeID = recipe.id
            unit = recipe.unit
            portion = recipe.amount.compact
            carbs = recipe.totalCarbs?.compact ?? ""
            if recipe.id == DemoDiary.oats.id { period = .breakfast }
            if let breakfastAmount {
                period = .breakfast
                portion = breakfastAmount.compact
                carbs = recipe.carbs.map { ($0 * breakfastAmount).compact } ?? ""
                time = .now
            }
        }
        guard let entry = original, let meal = entry.meal else { return }
        name = meal.name
        period = meal.period
        timing = meal.timing
        time = entry.time
        portion = meal.servings.compact
        unit = meal.unit
        carbs = meal.carbs?.compact ?? ""
        recipeID = meal.recipeID
        note = entry.value.note
    }

    private func clearRecipe() {
        recipeID = nil
        saveRecipe = false
        if original == nil { name = ""; unit = "serving"; portion = "1"; carbs = "" }
    }

    private func save() {
        guard !name.trimmed.isEmpty else { error = "Give this meal a name."; return }
        guard let quantity = portion.diaryNumber, quantity > 0 else {
            error = "Enter a portion greater than zero."
            return
        }
        let grams = carbs.diaryNumber
        guard carbs.trimmed.isEmpty || grams != nil else { error = "Check the total carbs or leave them blank."; return }
        if let recipe = selected, recipe.name != name.trimmed {
            error = "Clear the saved meal before renaming this entry."
            return
        }
        let newRecipe = saveRecipe && recipeID == nil
            ? Recipe(name: name.trimmed, unit: unit, carbs: grams.map { $0 / quantity }, savedAmount: quantity) : nil
        if newRecipe != nil && model.diary.recipes.contains(where: {
            $0.name.localizedCaseInsensitiveCompare(name.trimmed) == .orderedSame
        }) {
            error = "A saved meal has this name. Choose it above or use another name."
            return
        }
        let meal = Meal(name: name.trimmed, period: period, carbs: grams, recipeID: newRecipe?.id ?? recipeID,
                        servings: quantity, unit: unit, timing: timing, nutritionID: nutrition?.id,
                        hasDemoPhoto: original?.meal?.hasDemoPhoto ?? false)
        let date = timing == .unknown ? (original?.original.time ?? time) : time
        guard model.isDemo || date <= .now else { error = "Choose a time in the past."; return }
        let entry = Entry(id: id ?? draftID, source: selected == nil ? .manual : .recipe,
                          time: date, details: .meal(meal), note: note.trimmed)
        let isNew = original == nil
        let reason = isNew ? "A new \(period.rawValue.lowercased()) was logged." : "You corrected the meal on \(date.shortDay)."
        guard model.change(reason, { diary in
            if let newRecipe { diary.recipes.append(newRecipe) }
            if isNew { diary.addMeal(entry) }
            else { diary.correct(entry.id, to: entry.value) }
        }) else { return }
        if let newRecipe { recipeID = newRecipe.id; saveRecipe = false }
        model.day = date
        if let saved = model.diary.entry(entry.id), let match = model.diary.possibleMatch(for: saved) {
            model.open(.match(entry.id, match.id))
        } else {
            model.reveal(entry)
            model.toast(isNew ? "Meal saved" : "Meal updated")
        }
    }
}

struct MatchScreen: View {
    @Environment(AppModel.self) private var model
    let mealID: String
    let nutritionID: String

    var body: some View {
        SheetBody {
            if let meal = model.diary.entry(mealID), let nutrition = model.diary.entry(nutritionID) {
                Text("Is this the same meal?").font(.rounded(.title, .bold)).tracking(-0.65)
                Text("The times are close. Only link these entries if they describe the same food.")
                    .foregroundStyle(Paint.dim)
                VStack(spacing: 0) {
                    EntryRow(entry: meal)
                    Hairline()
                    EntryRow(entry: nutrition)
                }.surface(padding: 14)
                Footnote("I’ll keep \(nutrition.details.amount) from \(nutrition.source.name) and the meal time from your diary. You can unlink them later.", icon: "link")
                Button("Link as one meal") {
                    if model.change("The two records were confirmed as one meal.", { $0.match(meal: mealID, with: nutritionID) }) {
                        model.day = meal.time
                        model.show(.diary)
                        model.toast("Linked as one meal")
                    }
                }.buttonStyle(ActionStyle()).accessibilityIdentifier("confirmMatch")
                Button("Keep separate") {
                    if model.change(nil, { $0.dismissedPairs.insert(mealID + "|" + nutritionID) }) {
                        model.show(.diary)
                    }
                }.buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("keepSeparate")
            }
        }.sheetTitle("Possible match")
    }
}
