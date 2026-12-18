import AVFoundation
import PhotosUI
import SwiftUI
import Vision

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
            MealScan(name: $name, carbs: $carbs)
            if !model.diary.recipes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        FieldLabel("Saved meals")
                        Spacer()
                        if selected != nil {
                            Button("Clear") { clearRecipe() }.font(.rounded(.subheadline, .semibold))
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.diary.recipes) { recipe in recipeButton(recipe) }
                        }.padding(.vertical, 2)
                    }
                    .scrollClipDisabled()
                }
            }
            GlassField(placeholder: "Meal name", text: $name, identifier: "mealName", label: "Name")
            if let nutrition {
                HStack {
                    Text("Total carbs").font(.rounded(.body, .semibold))
                    Spacer()
                    Text(nutrition.details.amount).font(.rounded(.title3, .bold))
                }
                .padding(.horizontal, 18).frame(minHeight: 58)
                .glassChrome(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                Footnote("From \(nutrition.source.name). Unlink this record to change the nutrition.", icon: "link")
            } else {
                BigNumberField(label: "Total carbs", text: $carbs, unit: "g", identifier: "mealCarbs")
            }
            HStack(spacing: 10) {
                Text("Portion").font(.rounded(.body, .semibold))
                Spacer(minLength: 0)
                TextField("1", text: portionBinding)
                    .keyboardType(.decimalPad)
                    .font(.rounded(.title3, .semibold))
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 70)
                    .accessibilityLabel("Amount").accessibilityIdentifier("mealPortion")
                if let selected {
                    Text(selected.unit).font(.rounded(.body)).foregroundStyle(Paint.dim)
                } else {
                    Picker("Unit", selection: $unit) {
                        ForEach(["serving", "jar", "slice", "bowl", "cup", "g", "ml"], id: \.self) { Text($0).tag($0) }
                    }.labelsHidden()
                }
            }
            .padding(.horizontal, 18).frame(minHeight: 58)
            .glassChrome(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel("When")
                Picker("Time represents", selection: $timing) {
                    Text("Eaten").tag(MealTiming.confirmed)
                    Text("Saved").tag(MealTiming.recorded)
                    Text("Unknown").tag(MealTiming.unknown)
                }
                .pickerStyle(.segmented).controlSize(.large)
                .accessibilityIdentifier("mealTiming")
                if timing != .unknown {
                    WhenRow(label: timing == .confirmed ? "Ate at" : "Saved at", time: $time)
                }
            }
            ChoiceChips(options: MealPeriod.allCases.map { ($0, $0.rawValue) }, selection: $period, tint: Color(rgb: 0xF5A04A))
                .accessibilityIdentifier("mealPeriod")
            if selected == nil, nutrition == nil {
                Toggle("Save as a reusable meal", isOn: $saveRecipe)
                    .font(.rounded(.body, .semibold)).tint(Color(rgb: 0xF5A04A))
                    .padding(.horizontal, 18).frame(minHeight: 58)
                    .glassChrome(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .accessibilityIdentifier("saveRecipe")
            }
            GlassField(placeholder: "Note (optional)", text: $note, identifier: "entryNote", label: "Note")
            if original != nil {
                Footnote("The original entry will stay in history. This won’t change Apple Health or your saved recipe.", icon: "clock.arrow.circlepath")
            }
        }
        .onAppear { load() }
        .primaryAction {
            EditorFooter(title: original == nil ? "Save meal" : "Save correction", error: error,
                         tint: Color(rgb: 0xF5A04A), action: save)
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
                    Image("Oats").resizable().scaledToFill().frame(width: 38, height: 38).clipShape(Circle())
                } else {
                    Image(systemName: "fork.knife").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(rgb: 0x111111))
                        .frame(width: 38, height: 38).background(Color(rgb: 0xF5A04A), in: Circle())
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(recipe.name).font(.rounded(.subheadline, .bold)).foregroundStyle(Paint.ink)
                    Text(recipe.totalCarbs.map { "\($0.compact) g / \(recipe.portion)" } ?? "Carbs unknown")
                        .font(.footnote).foregroundStyle(Paint.dim)
                }
                if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(Paint.ink) }
            }
            .padding(.leading, 8).padding(.trailing, 16).frame(minHeight: 56)
            .glassChrome(in: Capsule(), tint: active ? Paint.sky : nil, interactive: true)
        }
        .buttonStyle(TouchStyle())
        .accessibilityIdentifier("recipe.\(recipe.id)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        time = .now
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
                VStack(spacing: 0) {
                    EntryRow(entry: meal)
                    Hairline()
                    EntryRow(entry: nutrition)
                }.surface(padding: 14)
                Footnote("Use \(nutrition.details.amount) from \(nutrition.source.name) and your diary’s meal time. You can unlink later.", icon: "link")
                Button("Keep separate") {
                    if model.change(nil, { $0.dismissedPairs.insert(mealID + "|" + nutritionID) }) {
                        model.show(.diary)
                    }
                }.buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("keepSeparate")
            }
        }
        .sheetTitle("Possible match")
        .primaryAction(model.diary.entry(mealID) != nil && model.diary.entry(nutritionID) != nil) {
            Button("Link as one meal") {
                guard let meal = model.diary.entry(mealID) else { return }
                if model.change("The two records were confirmed as one meal.", { $0.match(meal: mealID, with: nutritionID) }) {
                    model.reveal(meal)
                }
            }.buttonStyle(ActionStyle()).accessibilityIdentifier("confirmMatch")
        }
    }
}

/// Scan a meal with the camera or pick a photo. Everything runs on this iPhone.
/// The image classifier suggests a name. Text recognition reads the carbs from a nutrition label, if one is in the photo.
struct MealScan: View {
    @Binding var name: String
    @Binding var carbs: String
    @State private var camera = false
    @State private var picked: PhotosPickerItem?
    @State private var scanning = false
    @State private var suggestions: [String] = []
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button { openCamera() } label: {
                    Label("Scan meal", systemImage: "camera.viewfinder")
                        .font(.rounded(.headline, .bold))
                        .foregroundStyle(Color(rgb: 0x111111))
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .glassChrome(in: Capsule(), tint: Color(rgb: 0xF5A04A), interactive: true)
                }
                .buttonStyle(TouchStyle())
                .accessibilityIdentifier("scanMeal")
                PhotosPicker(selection: $picked, matching: .images) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 20, weight: .semibold)).foregroundStyle(Paint.ink)
                        .frame(width: 58, height: 58)
                        .glassChrome(in: Circle(), interactive: true)
                }
                .buttonStyle(TouchStyle())
                .accessibilityLabel("Choose a photo")
            }
            if scanning {
                ProgressView("Reading the photo on this iPhone…").font(.rounded(.subheadline))
            }
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { label in
                            Button(label) { name = label }
                                .font(.rounded(.body, .semibold)).foregroundStyle(Paint.ink)
                                .padding(.horizontal, 16).frame(minHeight: 44)
                                .glassChrome(in: Capsule(), interactive: true)
                                .buttonStyle(TouchStyle())
                        }
                    }.padding(.vertical, 2)
                }
                .scrollClipDisabled()
            }
            if let message { Footnote(message, icon: "camera.viewfinder") }
        }
        .fullScreenCover(isPresented: $camera) {
            MealCamera { image in
                camera = false
                if let image { scan(image) }
            }.ignoresSafeArea()
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    scan(image)
                } else {
                    message = "Choose a photo this iPhone can open."
                }
                picked = nil
            }
        }
    }

    private func openCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            message = "No camera here. Choose a photo instead."
            return
        }
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) { camera = true }
            else { message = "Camera access is off. Choose a photo instead, or allow the camera in Settings." }
        }
    }

    private func scan(_ image: UIImage) {
        scanning = true
        suggestions = []
        message = nil
        Task {
            let thumbnail = await image.byPreparingThumbnail(ofSize: CGSize(width: 1400, height: 1400))
            guard let source = (thumbnail ?? image).cgImage else {
                scanning = false
                message = "Couldn’t read this photo."
                return
            }
            let result = await Task.detached(priority: .userInitiated) { MealScan.read(source) }.value
            scanning = false
            suggestions = result.labels
            if let grams = result.carbs {
                if carbs.trimmed.isEmpty { carbs = grams.compact }
                message = "Read \(grams.compact) g carbs from the label."
            } else if result.labels.isEmpty {
                message = "Nothing recognized. Enter the meal yourself."
            }
            if name.trimmed.isEmpty, let first = result.labels.first { name = first }
        }
    }

    /// Words the classifier returns for almost every food photo. They are no help as a meal name.
    private static let generic: Set<String> = ["food", "dish", "meal", "plate", "tableware", "container", "cookware",
                                               "utensil", "bowl", "cup", "table", "wood", "structure", "liquid", "jar"]

    /// Carbohydrate words on nutrition labels in English, Slovak, Czech, German, French, Italian and Polish.
    private static let carbWords = ["carb", "sacharid", "uhľohydr", "uhlohydr", "kohlenhydrat", "glucide", "carboidrat", "węglowodan"]

    nonisolated private static func read(_ image: CGImage) -> (labels: [String], carbs: Double?) {
        let classify = VNClassifyImageRequest()
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image).perform([classify, text])
        let labels = (classify.results ?? [])
            .filter { $0.confidence > 0.3 }
            .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
            .filter { !generic.contains($0) }
            .prefix(3)
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
        let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return (Array(labels), carbs(in: lines))
    }

    /// Finds the first "carbohydrate … 48 g" value. The number can be on the same line or on the next line.
    nonisolated static func carbs(in lines: [String]) -> Double? {
        for (index, line) in lines.enumerated() {
            let lower = line.lowercased()
            guard carbWords.contains(where: { lower.contains($0) }) else { continue }
            for candidate in [line, index + 1 < lines.count ? lines[index + 1] : ""] {
                if let grams = grams(in: candidate) { return grams }
            }
        }
        return nil
    }

    nonisolated private static func grams(in line: String) -> Double? {
        guard let match = line.firstMatch(of: /(\d{1,3}(?:[.,]\d{1,2})?)\s*g\b/) else { return nil }
        return String(match.1).diaryNumber
    }
}
