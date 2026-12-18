import SwiftUI

struct EntryEditor: View {
    @Environment(AppModel.self) private var model
    let kind: LogKind
    let id: String?
    var checkID: String?
    @State private var date = Date()
    @State private var title = ""
    @State private var quantity = ""
    @State private var note = ""
    @State private var validation: String?
    @State private var isMg = false
    @State private var loaded = false

    private var original: Entry? { id.flatMap(model.diary.entry) }
    private var units: String { isMg ? "mg/dL" : "mmol/L" }

    @ViewBuilder
    var body: some View {
        if let checkID {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if model.diary.canRespondToCheck(checkID, now: context.date) {
                    editor
                } else {
                    ContentUnavailableView {
                        Label("Check-in closed", systemImage: "clock")
                    } description: {
                        Text("No entry was added. You can always log an injection separately in your diary.")
                    } actions: {
                        Button("Back to diary") { model.show(.diary) }
                    }
                }
            }
        } else {
            editor
        }
    }

    private var editor: some View { fields }

    /// Insulin names from earlier injections, newest first, for one-tap choice.
    private var recentInsulins: [String] {
        var seen = Set<String>()
        return model.diary.entries.sorted { $0.time > $1.time }.compactMap { entry -> String? in
            guard case .injection(let injection) = entry.details, seen.insert(injection.name).inserted else { return nil }
            return injection.name
        }.prefix(4).map { $0 }
    }

    /// Workout names from earlier entries, newest first.
    private var recentWorkouts: [String] {
        var seen = Set<String>()
        return model.diary.entries.sorted { $0.time > $1.time }.compactMap { entry -> String? in
            guard case .workout(let workout) = entry.details, seen.insert(workout.name).inserted else { return nil }
            return workout.name
        }.prefix(4).map { $0 }
    }

    private var fields: some View {
        SheetBody {
            switch kind {
            case .injection:
                BigNumberField(label: "Units taken", text: $quantity,
                               unit: quantity.diaryNumber == 1 ? "unit" : "units",
                               identifier: "insulinUnits", autofocus: id == nil)
                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel("Insulin")
                    if !recentInsulins.isEmpty {
                        ChoiceChips(options: recentInsulins.map { ($0, $0) }, selection: $title, tint: Paint.violet)
                    }
                    GlassField(placeholder: "Type or name", text: $title, identifier: "insulinName", label: "Insulin type")
                }
                WhenRow(label: "Taken", time: $date)
                let similar = model.diary.entries(on: date).filter {
                    guard $0.id != id, case .injection = $0.details else { return false }
                    return abs($0.time.timeIntervalSince(date)) <= 90 * 60
                }
                if let first = similar.first {
                    Footnote("Already logged at \(first.time.clock): \(first.details.amount) \(first.details.title).", icon: "doc.on.doc")
                }
            case .workout:
                BigNumberField(label: "Duration", text: $quantity, unit: "min", identifier: "duration", autofocus: id == nil)
                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel("Activity")
                    if !recentWorkouts.isEmpty {
                        ChoiceChips(options: recentWorkouts.map { ($0, $0) }, selection: $title, tint: Color(rgb: 0x3CCB9F))
                    }
                    GlassField(placeholder: "e.g. Cycling", text: $title, identifier: "workoutName", label: "Activity")
                }
                WhenRow(label: "Started", time: $date)
            case .glucose:
                BigNumberField(label: "Measured glucose", text: $quantity, unit: units, identifier: "glucoseValue", autofocus: id == nil)
                Picker("Units", selection: $isMg) {
                    Text("mmol/L").tag(false)
                    Text("mg/dL").tag(true)
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .onChange(of: isMg) { _, _ in quantity = "" }
                WhenRow(label: "Measured", time: $date)
            }
            if let original {
                Footnote("Originally from \(original.source.name). This correction only changes your diary.", icon: "clock.arrow.circlepath")
            }
        }
        .onAppear { load() }
        .primaryAction {
            EditorFooter(title: id == nil ? "Save" : "Save correction", error: validation, tint: kindColor) { submit() }
        }
        .sheetTitle(id == nil ? "Log \(kind.rawValue.lowercased())" : "Edit entry")
    }

    private var kindColor: Color {
        switch kind {
        case .injection: Color(rgb: 0xA77BF5)
        case .workout: Color(rgb: 0x3CCB9F)
        case .glucose: Color(rgb: 0xF2606F)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        date = .now
        if model.isDemo, let checkID, let entry = model.diary.entry(checkID) { date = entry.time }
        guard let original else { return }
        date = original.time
        note = original.value.note
        switch original.details {
        case .workout(let workout):
            title = workout.name
            quantity = String(workout.minutes)
        case .injection(let injection):
            title = injection.name
            quantity = injection.units.compact
        case .glucose(let value):
            quantity = value.compact
        default: break
        }
    }

    private func submit() {
        validation = nil
        if let checkID, !model.diary.canRespondToCheck(checkID) { return }
        guard model.isDemo || date <= .now else { validation = "Choose a time in the past."; return }
        switch kind {
        case .workout:
            guard !title.trimmed.isEmpty else { validation = "Add an activity name."; return }
            guard let duration = Int(quantity.trimmed), (1...1440).contains(duration) else {
                validation = "Enter the duration in whole minutes, up to 24 hours."
                return
            }
            save(.workout(Workout(name: title.trimmed, minutes: duration)))
        case .injection:
            guard !title.trimmed.isEmpty else { validation = "Enter the type or name on the label."; return }
            guard let units = quantity.diaryNumber, units > 0 else {
                validation = "Check the number of units you already took."
                return
            }
            save(.injection(Injection(name: title.trimmed, units: units)))
        case .glucose:
            guard let reading = quantity.diaryNumber, reading > 0 else {
                validation = "Enter a measured value in \(units)."
                return
            }
            guard reading <= (isMg ? 1000 : 55.6) else {
                validation = "Check the value and selected units. This number is outside the diary’s supported range."
                return
            }
            save(.glucose(isMg ? reading / 18 : reading))
        }
    }

    private func save(_ details: Details) {
        let item = Entry(id: id ?? UUID().uuidString, source: .manual, time: date, details: details, note: note.trimmed)
        let verb = id == nil ? "added" : "corrected"
        var accepted = true
        guard model.change("You \(verb) \(kind.rawValue.lowercased()) data for \(date.shortDay).", { diary in
            if let checkID { accepted = diary.saveConfirmedInjection(item, forCheck: checkID) }
            else if let id { diary.correct(id, to: item.value) }
            else { diary.entries.append(item) }
        }), accepted else { return }
        model.reveal(item)
    }
}
