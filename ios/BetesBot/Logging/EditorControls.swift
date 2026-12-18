import SwiftUI

enum LogKind: String, Hashable {
    case workout = "Workout", injection = "Insulin", glucose = "Glucose"
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Avoid accepting a partial parse or treating a decimal comma as a grouping separator.
    var diaryNumber: Double? {
        let value = trimmed.replacingOccurrences(of: ",", with: ".")
        let pieces = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(pieces.count), pieces[0].count <= 6,
              pieces.count == 1 || (1...2).contains(pieces[1].count),
              pieces.allSatisfy({ $0.allSatisfy({ $0.isASCII && $0.isNumber }) }),
              let number = Double(value), number.isFinite else { return nil }
        return number
    }
}

struct InputCard<Content: View>: View {
    var title: String?
    @ViewBuilder let content: () -> Content

    init(_ title: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let title { Text(title).font(.rounded(.headline, .bold)).padding(.leading, 3) }
            VStack(alignment: .leading, spacing: 13) { content() }
                .surface(radius: 22, padding: 16)
        }
    }
}

struct TextRow: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    var number = false
    var suffix: String?
    var identifier: String?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                              : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text(title).font(.rounded(.subheadline)).layoutPriority(1)
            if !type.isAccessibilitySize { Spacer(minLength: 0) }
            TextField(placeholder, text: $text)
                .keyboardType(number ? .decimalPad : .default)
                .multilineTextAlignment(type.isAccessibilitySize ? .leading : .trailing)
                .foregroundStyle(Paint.ink)
                .font(.body)
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier ?? title)
            if let suffix { Text(suffix).foregroundStyle(Paint.dim).font(.subheadline) }
        }.frame(minHeight: 34)
    }
}

struct TimeRow: View {
    let label: String
    @Binding var time: Date
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let latest = model.isDemo ? (model.diary.demoDay ?? .now).at(23, 59) : .now
        if type.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 9) {
                Text(label).font(.rounded(.subheadline))
                DatePicker("\(label) date", selection: $time, in: ...max(time, latest), displayedComponents: .date)
                    .datePickerStyle(.compact).labelsHidden()
                DatePicker("\(label) time", selection: $time, in: ...max(time, latest), displayedComponents: .hourAndMinute)
                    .datePickerStyle(.compact).labelsHidden()
            }
        } else {
            DatePicker(label, selection: $time, in: ...max(time, latest), displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.compact).font(.rounded(.subheadline))
        }
    }
}

struct EditorFooter: View {
    let title: String
    var error: String?
    var enabled = true
    /// When set, the button is a tinted glass capsule in the color of the entry kind.
    var tint: Color?
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.footnote.weight(.medium)).foregroundStyle(Paint.orange).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .glassChrome(in: Capsule())
                    .accessibilityIdentifier("validation")
            }
            Group {
                if let tint {
                    Button(title, action: action).buttonStyle(GlassSaveStyle(tint: tint))
                } else {
                    Button(title, action: action).buttonStyle(ActionStyle())
                }
            }
            .disabled(!enabled)
            .accessibilityIdentifier("saveEntry")
        }
    }
}

struct MemoField: View {
    @Binding var value: String
    var hint = "Add details for this entry"

    var body: some View {
        InputCard("Note") {
            TextField(hint, text: $value, axis: .vertical)
                .lineLimit(2...8)
                .textInputAutocapitalization(.sentences)
                .accessibilityLabel("Note").accessibilityIdentifier("entryNote")
        }
    }
}

extension AppModel {
    var logTime: Date {
        // The fictional diary has its own clock. Start new drafts at the last event in the replay.
        if let anchor = diary.demoDay, Calendar.current.isDate(day, inSameDayAs: anchor) {
            return diary.hasDemoTrace ? anchor.at(12) : anchor.at(9, 30)
        }
        let now = Date.now
        if Calendar.current.isDate(day, inSameDayAs: now) { return now }
        return day.at(Calendar.current.component(.hour, from: now), Calendar.current.component(.minute, from: now))
    }
}
