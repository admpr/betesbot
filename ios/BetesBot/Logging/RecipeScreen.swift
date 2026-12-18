import SwiftUI

struct RecipeScreen: View {
    @Environment(AppModel.self) private var model
    @State private var adding = false
    @State private var name = ""
    @State private var grams = ""
    @State private var unit = "serving"
    @State private var ingredients = ""
    @State private var error: String?

    var body: some View {
        SheetBody {
            if adding || model.diary.recipes.isEmpty {
                InputCard("New saved meal") {
                    TextRow(title: "Name", placeholder: "e.g. My usual oats", text: $name, identifier: "recipeName")
                    Hairline()
                    HStack {
                        Text("One portion").font(.rounded(.subheadline))
                        Spacer()
                        Picker("Portion", selection: $unit) {
                            ForEach(["serving", "jar", "slice", "bowl", "cup"], id: \.self) { Text($0).tag($0) }
                        }.labelsHidden()
                    }
                    Hairline()
                    TextRow(title: "Carbs per \(unit)", placeholder: "Unknown", text: $grams, number: true, suffix: "g")
                    Hairline()
                    TextField("Ingredients or preparation", text: $ingredients, axis: .vertical).lineLimit(2...5)
                }
                if let error { Text(error).font(.footnote).foregroundStyle(Paint.orange) }
                if !model.diary.recipes.isEmpty {
                    Button("Cancel") { adding = false }.buttonStyle(ActionStyle(secondary: true))
                }
            } else {
                Text("Pick a meal to log it. Changing a portion or adding a note won’t affect earlier entries.")
                    .foregroundStyle(Paint.dim)
                ForEach(model.diary.recipes) { recipe in
                    Button { model.open(.useRecipe(recipe.id)) } label: {
                        HStack(alignment: .top, spacing: 13) {
                            if recipe.id == DemoDiary.oats.id {
                                Image("Oats").resizable().scaledToFill().frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            } else {
                                TileIcon(symbol: "fork.knife", color: Paint.orange, background: Paint.apricot)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text(recipe.name).font(.rounded(.headline, .bold))
                                Text(recipe.totalCarbs.map { "\($0.compact) g carbs for \(recipe.portion)" } ?? "Carbs unconfirmed")
                                    .font(.subheadline).foregroundStyle(Paint.dim)
                                if !recipe.ingredients.isEmpty {
                                    Text(recipe.ingredients).font(.footnote).foregroundStyle(Paint.dim)
                                }
                            }
                            Spacer(minLength: 0)
                            Forward().padding(.top, 6)
                        }.surface().multilineTextAlignment(.leading)
                    }.buttonStyle(TouchStyle())
                }
                Button("Add a saved meal") { adding = true }.buttonStyle(ActionStyle())
            }
        }
        .sheetTitle("Saved meals")
        .primaryAction(adding || model.diary.recipes.isEmpty) {
            Button("Save meal template") { save() }.buttonStyle(ActionStyle()).accessibilityIdentifier("saveTemplate")
        }
    }

    private func save() {
        guard !name.trimmed.isEmpty else { error = "Give this meal a name."; return }
        guard !model.diary.recipes.contains(where: {
            $0.name.localizedCaseInsensitiveCompare(name.trimmed) == .orderedSame
        }) else { error = "A meal with this name is already saved."; return }
        guard grams.trimmed.isEmpty || grams.diaryNumber != nil else { error = "Check your carb entry."; return }
        let recipe = Recipe(name: name.trimmed, unit: unit, carbs: grams.diaryNumber, ingredients: ingredients.trimmed)
        if model.change(nil, { $0.recipes.append(recipe) }) {
            name = ""
            grams = ""
            ingredients = ""
            error = nil
            adding = false
        }
    }
}
