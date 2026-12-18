import SwiftUI

struct TabDock: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    let selected = model.tab == tab
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { model.tab = tab }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.icon)
                                .symbolVariant(selected ? .fill : .none)
                                .font(.system(size: 19, weight: .semibold))
                                .frame(height: 22)
                            if !type.isAccessibilitySize {
                                Text(tab.rawValue)
                                    .font(.rounded(.caption2, .bold))
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .padding(.horizontal, 2)
                        .foregroundStyle(selected ? Paint.tint : Paint.dim)
                        .background {
                            if selected {
                                Capsule().fill(Paint.sky).matchedGeometryEffect(id: "tab", in: selection)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.rawValue)
                    .accessibilityIdentifier("tab.\(tab.rawValue)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(5)
            .background(Paint.paper, in: Capsule())
            .overlay(Capsule().strokeBorder(Paint.line.opacity(0.6), lineWidth: 0.6))
            .shadow(color: Paint.shadow.opacity(0.09), radius: 15, y: 5)
            Button { model.open(.add) } label: {
                Image(systemName: "plus").font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.white).frame(width: 62, height: 62)
                    .background(LinearGradient(colors: [Color(rgb: 0x517BFF), Color(rgb: 0x304AE4)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    .shadow(color: Paint.action.opacity(0.21), radius: 10, y: 5)
            }
            .buttonStyle(TouchStyle())
            .accessibilityLabel("Add entry").accessibilityIdentifier("addEntry")
        }
        .sensoryFeedback(.selection, trigger: model.tab)
    }
}

struct TopBar: View {
    @Environment(AppModel.self) private var model
    let title: String
    var dateButton = false
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        HStack(spacing: 10) {
            if dateButton {
                Button { model.open(.calendar) } label: {
                    HStack(spacing: 8) {
                        heading
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(Paint.dim)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(TouchStyle())
                .accessibilityLabel("Choose day, \(model.day.longDay)")
                .accessibilityIdentifier("chooseDay")
            } else {
                heading.accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            if model.isDemo {
                Button { model.open(.demo) } label: { badge }
                    .buttonStyle(TouchStyle())
                    .accessibilityIdentifier("diaryMode")
            } else {
                badge
            }
            if dateButton {
                Button { model.open(.settings) } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Paint.ink)
                        .frame(width: 40, height: 40)
                        .background(Paint.paper, in: Circle())
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(TouchStyle())
                .accessibilityLabel("Settings").accessibilityIdentifier("settings")
            }
        }
        .padding(.top, 5)
    }

    private var badge: some View {
        HStack(spacing: 5) {
            Image(systemName: model.isDemo ? "play.circle.fill" : "lock.fill")
                .font(.system(size: 13, weight: .semibold))
            Text(model.isDemo ? "Demo" : "Private").font(.rounded(.caption, .bold))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge).fixedSize()
        }
        .foregroundStyle(model.isDemo ? Paint.tint : Paint.green)
        .padding(.horizontal, 11)
        .frame(minHeight: 29)
        .background(model.isDemo ? Paint.sky : Paint.mint, in: Capsule())
        .frame(minHeight: 44).contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.mode.name)
    }

    private var heading: some View {
        Text(title).font(.rounded(.largeTitle, .bold)).tracking(-1.1)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .lineLimit(1).minimumScaleFactor(0.62).foregroundStyle(Paint.ink)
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
