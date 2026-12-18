import SwiftUI

// Large Liquid Glass controls for the entry editors. They aim at one-handed, fast entry.

/// The main number of an entry (units, carbs, minutes, glucose) in a large glass field.
/// A tap anywhere on the field opens the number pad.
struct BigNumberField: View {
    let label: String
    @Binding var text: String
    let unit: String
    var identifier: String
    var autofocus = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text(label).font(.rounded(.subheadline, .semibold)).foregroundStyle(Paint.dim)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField("0", text: $text)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 56, weight: .semibold, design: .rounded)).monospacedDigit()
                    .multilineTextAlignment(.center)
                    .fixedSize()
                    .focused($focused)
                    .accessibilityLabel(label)
                    .accessibilityIdentifier(identifier)
                Text(unit).font(.rounded(.title3, .medium)).foregroundStyle(Paint.dim)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .contentShape(.rect)
        .onTapGesture { focused = true }
        .glassChrome(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .task {
            guard autofocus else { return }
            // Wait for the sheet to settle, then open the number pad.
            try? await Task.sleep(for: .milliseconds(450))
            focused = true
        }
    }
}

/// A large single-line text field on glass.
struct GlassField: View {
    let placeholder: String
    @Binding var text: String
    var identifier: String
    var label: String?

    var body: some View {
        TextField(placeholder, text: $text)
            .font(.rounded(.title3, .medium))
            .textInputAutocapitalization(.sentences)
            .submitLabel(.done)
            .padding(.horizontal, 20)
            .frame(minHeight: 58)
            .glassChrome(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .accessibilityLabel(label ?? placeholder)
            .accessibilityIdentifier(identifier)
    }
}

/// A row of large glass chips for a quick choice. The selected chip is tinted.
struct ChoiceChips<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var tint: Color = Paint.action

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassGroup(spacing: 4) {
                HStack(spacing: 8) {
                    ForEach(options, id: \.value) { option in
                        let selected = option.value == selection
                        Button { selection = option.value } label: {
                            Text(option.title)
                                .font(.rounded(.body, .semibold))
                                .foregroundStyle(selected ? Color(rgb: 0x111111) : Paint.ink)
                                .padding(.horizontal, 18)
                                .frame(minHeight: 46)
                                .glassChrome(in: Capsule(), tint: selected ? tint : nil, interactive: true)
                        }
                        .buttonStyle(TouchStyle())
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// When the event happened. New entries start at the current date and time.
struct WhenRow: View {
    let label: String
    @Binding var time: Date
    @Environment(AppModel.self) private var model

    var body: some View {
        let latest = model.isDemo ? max(.now, (model.diary.demoDay ?? .now).at(23, 59)) : .now
        HStack(spacing: 10) {
            Text(label).font(.rounded(.body, .semibold))
            Spacer(minLength: 0)
            if abs(time.timeIntervalSinceNow) > 120 {
                Button("Now") { time = .now }
                    .font(.rounded(.subheadline, .semibold))
                    .buttonStyle(TouchStyle())
                    .accessibilityIdentifier("timeNow")
            }
            DatePicker(label, selection: $time, in: ...max(time, latest), displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 58)
        .glassChrome(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// A small label above a group of controls.
struct FieldLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.rounded(.subheadline, .semibold)).foregroundStyle(Paint.dim).padding(.leading, 4)
    }
}

/// The save button of an editor: a large tinted glass capsule.
struct GlassSaveStyle: ButtonStyle {
    var tint: Color = Paint.action
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(.headline, .bold))
            .foregroundStyle(Color(rgb: 0x111111))
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Capsule())
            .glassChrome(in: Capsule(), tint: tint, interactive: true)
            .opacity(enabled ? (configuration.isPressed && !hasLiquidGlass ? 0.8 : 1) : 0.45)
    }
}

extension View {
    /// A full-width content card on glass, with the same corner radius as the large number fields.
    func glassCard(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassChrome(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}
