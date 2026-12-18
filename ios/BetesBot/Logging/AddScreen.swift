import SwiftUI

struct AddScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    private var stack: Bool { type >= .xxxLarge }

    var body: some View {
        let row = stack ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        SheetBody {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.day.longDay).font(.rounded(.title3, .bold)).tracking(-0.4)
                Spacer(minLength: 0)
                Label(model.isDemo ? "Demo" : "Private", systemImage: model.isDemo ? "play.circle.fill" : "lock.fill")
                    .font(.rounded(.caption, .bold)).foregroundStyle(model.isDemo ? Paint.tint : Paint.green)
            }.padding(.horizontal, 2)
            VStack(spacing: 12) {
                row {
                    option("Meal", icon: "fork.knife", color: Paint.orange, fill: Paint.apricot,
                           id: "addMeal", page: .meal(nil))
                    option("Workout", icon: "dumbbell.fill", color: Paint.green, fill: Paint.mint,
                           id: "addWorkout", page: .edit(.workout, nil))
                }
                row {
                    option("Injection taken", icon: "syringe.fill", color: Paint.violet, fill: Paint.lilac,
                           id: "addInsulin", page: .edit(.injection, nil))
                    option("Glucose", icon: "drop.fill", color: Paint.tint, fill: Paint.sky,
                           id: "addGlucose", page: .edit(.glucose, nil))
                }
            }
            if model.isDemo {
                RowLink(icon: "camera.fill", title: "Meal from a photo") { model.open(.photo) }
                    .accessibilityIdentifier("addPhoto").surface(padding: 12)
                Footnote("Use the private diary for personal records.", icon: "lock")
            } else {
                RowLink(icon: "square.and.arrow.down", title: "Data sources", detail: "FreeStyle Libre and Apple Health") {
                    model.open(.sources)
                }.accessibilityIdentifier("importRecords").surface(padding: 12)
            }
        }
        .sheetTitle("Add entry")
    }

    private func option(_ title: String, icon: String, color: Color, fill: Color, id: String, page: Page) -> some View {
        let layout = stack ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        return Button { model.open(page) } label: {
            layout {
                TileIcon(symbol: icon, color: color, background: fill, size: 43)
                Text(title).font(.rounded(.body, .bold)).foregroundStyle(Paint.ink)
                    .multilineTextAlignment(.leading).minimumScaleFactor(0.86)
            }
            .padding(15)
            .frame(maxWidth: .infinity, minHeight: stack ? 76 : 105, alignment: .leading)
            .background(Paint.paper, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(TouchStyle())
        .accessibilityIdentifier(id)
    }
}
