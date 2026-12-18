import SwiftUI

struct TopBar: View {
    @Environment(AppModel.self) private var model
    var title: String?
    /// Shows the day switcher and the Insights button on the left (Diary tab).
    var showsDay = false

    var body: some View {
        HStack(spacing: 10) {
            if showsDay {
                GlassGroup(spacing: 6) {
                    HStack(spacing: 8) {
                        DayChip()
                        circle("chart.xyaxis.line", label: "Insights", id: "insights") { model.open(.insights) }
                    }
                }
            }
            if let title {
                Text(title).font(.rounded(.largeTitle, .bold)).tracking(-1.1)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .lineLimit(1).minimumScaleFactor(0.62).foregroundStyle(Paint.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            // From main: the demo controls in the demo diary, and the 30-day presentation when Libre is linked.
            if showsDay && (model.isDemo || model.diary.linkedKey != nil) {
                Button {
                    if model.isDemo { model.open(.demo) }
                    else { model.open(.presentation) }
                } label: {
                    Label(model.presentingMonth ? "30 days" : model.isDemo ? "Demo" : "Present",
                          systemImage: "play.circle")
                        .font(.rounded(.subheadline, .semibold)).foregroundStyle(Paint.ink)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                }
                .buttonStyle(MorphGlassStyle(rest: 22, pressed: 13))
                .accessibilityIdentifier("diaryMode")
            }
            circle("gearshape", label: "Settings", id: "settings") { model.open(.settings) }
        }
        .frame(minHeight: 44)
        .padding(.top, 5)
    }

    /// A round glass icon button. It morphs to a squircle while pressed.
    private func circle(_ symbol: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Paint.ink)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(MorphGlassStyle(rest: 22, pressed: 13))
        .accessibilityLabel(label).accessibilityIdentifier(id)
    }
}

/// The small glass button on the glucose card that shows the diary day and opens the day picker.
struct DayChip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.open(.calendar) } label: {
            HStack(spacing: 5) {
                Text(title).font(.rounded(.subheadline, .bold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(Paint.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .glassChrome(in: Capsule(), interactive: true)
        }
        .buttonStyle(TouchStyle())
        .accessibilityLabel("Choose day, \(model.day.longDay)")
        .accessibilityIdentifier("chooseDay")
    }

    private var title: String {
        if Calendar.current.isDateInToday(model.day) { return "Today" }
        if Calendar.current.isDateInYesterday(model.day) { return "Yesterday" }
        return model.day.shortDay
    }
}

struct DayPicker: View {
    @Environment(AppModel.self) private var model
    private var latest: Date { max(Date.now, model.diary.demoDay ?? .now) }

    var body: some View {
        SheetBody {
            DatePicker("Diary date", selection: Binding(
                get: { min(model.day, latest) },
                set: { date in
                    model.day = date
                    model.close()
                }
            ), in: ...latest, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .surface(padding: 12)
            if !Calendar.current.isDateInToday(model.day) {
                Button("Go to today") {
                    model.day = .now
                    model.close()
                }
                .buttonStyle(ActionStyle(secondary: true))
            }
        }
        .sheetTitle("Choose a day")
    }
}
