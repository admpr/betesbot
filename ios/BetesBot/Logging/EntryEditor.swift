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
    @State private var confirmingInjection = false
    @State private var isMg = false
    @State private var loaded = false
    private enum Field { case title, amount, note }
    @FocusState private var focused: Field?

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

    @ViewBuilder private var editor: some View {
        if confirmingInjection, let amount = quantity.diaryNumber, amount > 0 {
            injectionReview(Injection(name: title.trimmed, units: amount))
        } else {
            fields
        }
    }

    private func injectionReview(_ injection: Injection) -> some View {
        SheetBody {
            VStack(alignment: .leading, spacing: 10) {
                TileIcon(symbol: "syringe.fill", color: Paint.violet, background: Paint.lilac, size: 54)
                Text("Check your entry").font(.rounded(.title, .bold))
                Text("Confirm only if these details match an injection you already took.")
                    .foregroundStyle(Paint.dim)
            }
            InputCard {
                Text(injection.name).font(.rounded(.title2, .bold))
                Hairline()
                LabeledContent("Amount taken", value: Details.injection(injection).amount)
                Hairline()
                LabeledContent("Taken at", value: "\(date.shortDay) · \(date.clock)")
                if !note.trimmed.isEmpty { Hairline(); Text(note.trimmed) }
            }
            let similar = model.diary.entries(on: date).filter {
                guard $0.id != id, case .injection = $0.details else { return false }
                return abs($0.time.timeIntervalSince(date)) <= 90 * 60
            }
            if !similar.isEmpty {
                InputCard("Already in your diary") {
                    ForEach(similar) { item in
                        LabeledContent("\(item.time.clock) · \(item.details.title)", value: item.details.amount)
                    }
                    Footnote("Check whether you’ve already logged this injection.", icon: "doc.on.doc")
                }
            }
            Footnote("This only saves a diary entry. BetesBot doesn’t calculate doses.", icon: "lock")
            Button("Confirm and save") {
                save(.injection(injection))
            }
            .buttonStyle(ActionStyle()).accessibilityIdentifier("confirmInjection")
            Button("Edit details") { confirmingInjection = false }
                .buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("editInjection")
        }
        .sheetTitle("Review injection")
    }

    private var fields: some View {
        SheetBody {
            switch kind {
            case .workout:
                InputCard("Workout details") {
                    TextRow(title: "Activity", placeholder: "e.g. Cycling", text: $title, identifier: "workoutName")
                        .focused($focused, equals: .title).submitLabel(.next).onSubmit { focused = .amount }
                    Hairline()
                    TextRow(title: "Duration", placeholder: "Minutes", text: $quantity,
                            number: true, suffix: "min", identifier: "duration")
                        .focused($focused, equals: .amount)
                    Hairline()
                    TimeRow(label: "Started", time: $date)
                    if let minutes = Int(quantity.trimmed), (1...1440).contains(minutes) {
                        Text("Ends at \(date.offset(minutes: minutes).clock)").font(.footnote).foregroundStyle(Paint.dim)
                    }
                }
            case .injection:
                InputCard("Injection already taken") {
                    TextRow(title: "Insulin type", placeholder: "Type or name", text: $title, identifier: "insulinName")
                        .focused($focused, equals: .title).submitLabel(.next).onSubmit { focused = .amount }
                    Hairline()
                    TextRow(title: "Amount taken", placeholder: "Units", text: $quantity,
                            number: true, suffix: "units", identifier: "insulinUnits")
                        .focused($focused, equals: .amount)
                    Hairline()
                    TimeRow(label: "Taken", time: $date)
                }
                Footnote("Only record an injection you already took. This entry won’t calculate or recommend a dose.", icon: "syringe")
                    .surface(Paint.lilac, radius: 20, padding: 15)
                let already = model.diary.entries(on: date).filter {
                    if case .injection = $0.details { return $0.id != id }
                    return false
                }
                if !already.isEmpty {
                    InputCard("Confirmed on \(date.shortDay)") {
                        ForEach(already) { item in
                            HStack {
                                Text("\(item.time.clock) · \(item.details.title)")
                                Spacer()
                                Text(item.details.amount)
                            }.font(.subheadline)
                        }
                    }
                }
            case .glucose:
                InputCard("Measured reading") {
                    Picker("Units", selection: $isMg) {
                        Text("mmol/L").tag(false)
                        Text("mg/dL").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: isMg) { _, _ in quantity = "" }
                    TextRow(title: "Glucose", placeholder: "Value", text: $quantity,
                            number: true, suffix: units, identifier: "glucoseValue")
                        .focused($focused, equals: .amount)
                    Hairline()
                    TimeRow(label: "Measured", time: $date)
                }
                Footnote("Enter a value you measured. The diary shows readings in mmol/L and doesn’t provide alerts.")
            }
            MemoField(value: $note).focused($focused, equals: .note)
            if let original {
                Footnote("Originally from \(original.source.name). This correction only changes your diary.", icon: "clock.arrow.circlepath")
            }
        }
        .onAppear { load() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if focused != nil {
                    Button(focused == .title ? "Next" : "Done") {
                        focused = focused == .title ? .amount : nil
                    }.fontWeight(.semibold)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            EditorFooter(title: kind == .injection ? "Review injection" : id == nil ? "Save entry" : "Save correction",
                         error: validation) { submit() }
        }
        .sheetTitle(id == nil ? "Log \(kind.rawValue.lowercased())" : "Edit entry")
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        date = model.logTime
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
        focused = nil
        validation = nil
        if let checkID, !model.diary.canRespondToCheck(checkID) { confirmingInjection = false; return }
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
            confirmingInjection = true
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
        model.toast(id == nil ? "Entry saved" : "Entry updated")
    }
}
