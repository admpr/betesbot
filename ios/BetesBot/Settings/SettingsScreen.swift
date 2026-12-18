import SwiftUI

struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var deleteRequested = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
            TopBar(title: "Settings")
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 12) {
                    BotMark(size: 50)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("BetesBot").font(.rounded(.title2, .bold))
                        Text(model.mode.name).font(.rounded(.subheadline)).foregroundStyle(Paint.tint)
                    }
                }
                Text(model.presentingMonth ? "Temporary demo. Your saved diaries stay separate." : model.isDemo
                     ? "Fictional records, separate from your private diary."
                     : "Your diary stays on this iPhone.")
                    .font(.subheadline).foregroundStyle(Paint.dim)
                Button(model.presentingMonth ? "End presentation" : model.isDemo ? "Open private diary" : "Open demo diary") {
                    model.selectMode(model.isDemo ? .personal : .demo)
                }
                .buttonStyle(ActionStyle(secondary: true))
                .accessibilityIdentifier("switchDiary")
            }.surface()
            VStack(spacing: 0) {
                if !model.presentingMonth {
                    RowLink(icon: "calendar", title: "Present 30 days") { model.open(.presentation) }
                    Hairline()
                }
                if model.isDemo {
                    RowLink(icon: "play.circle.fill", title: "Demo controls") {
                        model.open(.demo)
                    }.accessibilityIdentifier("demoControls")
                } else {
                    RowLink(icon: "square.and.arrow.down", title: "Data sources", detail: "FreeStyle Libre and Apple Health") {
                        model.open(.sources)
                    }.accessibilityIdentifier("sources")
                    Hairline()
                    RowLink(icon: "paintpalette", title: "Chart colors", color: Paint.violet, fill: Paint.lilac) {
                        model.open(.range)
                    }.accessibilityIdentifier("chartColors")
                }
                Hairline()
                RowLink(icon: "bell.badge", title: "Diary reminders",
                        detail: model.diary.reminderMeal.map { "\($0.rawValue) log check" } ?? "Off",
                        color: Paint.orange, fill: Paint.apricot) { model.open(.reminders) }
                    .accessibilityIdentifier("reminders")
                Hairline()
                RowLink(icon: "bookmark", title: "Saved meals",
                        detail: "\(model.diary.recipes.count) saved", color: Paint.green, fill: Paint.mint) {
                    model.open(.recipes)
                }.accessibilityIdentifier("savedMeals")
            }.surface(padding: 15)
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Text("This diary reviews history. It doesn’t monitor emergencies, predict glucose, give dosing advice or replace Libre alarms.")
                    Text("Corrections apply only here. Deleting the app removes both local diaries. They’re excluded from device backups.")
                }
                .padding(.top, 8).font(.subheadline).foregroundStyle(Paint.dim)
            } label: {
                Label("About your records", systemImage: "lock.shield").font(.rounded(.subheadline))
            }.surface()
            if !model.isDemo {
                Button("Erase private diary", role: .destructive) { deleteRequested = true }
                    .font(.rounded(.subheadline)).frame(minHeight: 44)
                    .confirmationDialog("Erase your private diary from this iPhone?", isPresented: $deleteRequested, titleVisibility: .visible) {
                        Button("Erase private diary", role: .destructive) {
                            if model.libre.disconnect(in: model, eraseDiary: true) {
                                model.conversation = []
                                model.day = .now
                                model.show(.diary)
                            }
                        }
                    } message: { Text("This stops sync and permanently deletes local entries, imports and notes. Your demo and original records won’t change.") }
            }
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
    }
}
