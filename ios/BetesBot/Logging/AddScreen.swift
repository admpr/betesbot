import SwiftUI

struct AddScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SheetBody {
            VStack(alignment: .leading, spacing: 6) {
                Text("What did you log?").font(.rounded(.title, .bold)).tracking(-0.65)
                Text("\(model.day.longDay) · \(model.mode.name)").foregroundStyle(Paint.dim).font(.subheadline)
            }.padding(.horizontal, 2)
            VStack(spacing: 0) {
                RowLink(icon: "fork.knife", title: "Meal", detail: "Use a saved meal or enter food",
                        color: Paint.orange, fill: Paint.apricot) { model.open(.meal(nil)) }
                    .accessibilityIdentifier("addMeal")
                Hairline()
                RowLink(icon: "dumbbell.fill", title: "Workout", detail: "Activity, time and duration",
                        color: Paint.green, fill: Paint.mint) { model.open(.edit(.workout, nil)) }
                    .accessibilityIdentifier("addWorkout")
                Hairline()
                RowLink(icon: "syringe.fill", title: "Insulin", detail: "Record an injection you already took",
                        color: Paint.violet, fill: Paint.lilac) { model.open(.edit(.injection, nil)) }
                    .accessibilityIdentifier("addInsulin")
                Hairline()
                RowLink(icon: "drop.fill", title: "Glucose", detail: "Enter a measured reading") {
                    model.open(.edit(.glucose, nil))
                }.accessibilityIdentifier("addGlucose")
            }.surface(padding: 15)
            if model.isDemo {
                RowLink(icon: "camera.fill", title: "Meal from a photo", detail: "Try the two-jar demo") {
                    model.open(.photo)
                }.accessibilityIdentifier("addPhoto").surface(padding: 15)
                Footnote("This diary is fictional. Switch to your private diary before entering personal data.", icon: "play.circle")
            } else {
                RowLink(icon: "square.and.arrow.down", title: "Import records", detail: "LibreView and Apple Health") {
                    model.open(.sources)
                }.surface(padding: 15)
                Footnote("Records stay on this iPhone. You can correct an entry later.", icon: "lock")
            }
        }
        .sheetTitle("Add entry")
    }
}
