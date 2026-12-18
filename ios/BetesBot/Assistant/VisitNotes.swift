import SwiftUI

struct RangeDay: Identifiable {
    let day: Date
    let values: [Reading]
    let outliers: [Reading]
    let gaps: [(Date, Date)]
    let conflicts: Int
    var id: Date { day }
}

extension Diary {
    var rangeDays: [RangeDay] {
        guard demoDay != nil, let reviewRange else { return [] }
        let days = Dictionary(grouping: readings) { Calendar.current.startOfDay(for: $0.time) }
        return days.keys.sorted(by: >).compactMap { day in
            guard let dayReadings = days[day] else { return nil }
            let trace = TraceWindow(day: day, samples: dayReadings, hours: 24)
            let samples = trace.pieces.flatMap { $0 }
            let outside = samples.filter { !reviewRange.contains($0.mmol) }
            return RangeDay(day: day, values: samples, outliers: outside, gaps: trace.gaps, conflicts: trace.conflicts.count)
        }
    }

    var rangeNote: String {
        guard let range = reviewRange, demoDay != nil else { return "" }
        let context = rangeDays.filter { !$0.outliers.isEmpty || !$0.gaps.isEmpty || $0.conflicts > 0 }
        let examples = context.map { day -> String in
            let count = day.outliers.count
            let gaps = day.gaps.map { "\($0.0.clock)–\($0.1.clock)" }.joined(separator: ", ")
            let times = day.outliers.prefix(2).map { "\($0.displayValue(in: range)) at \($0.time.clock)" }
            var line = "\(day.day.shortDay): \(count) outside"
            if !times.isEmpty { line += " (\(times.joined(separator: ", ")))" }
            if !gaps.isEmpty { line += ", gaps \(gaps)" }
            if day.conflicts > 0 { line += ", conflicting timestamps excluded (\(day.conflicts))" }
            return line
        }
        let label = "Review of available readings against \(range.lowerBound.compact)–\(range.upperBound.compact) mmol/L."
        return ([label] + examples).joined(separator: "\n")
    }
}

struct NoteScreen: View {
    @Environment(AppModel.self) private var model
    var prepare = false
    @State private var include = false
    @State private var includeRange = false
    @State private var notes = ""
    @State private var summary = ""
    @State private var loaded = false
    @FocusState private var writing: Bool

    private var generated: String { model.diary.comparison.note }
    private var stale: Bool {
        guard let basis = model.diary.summaryBasis else { return false }
        return basis != generated && model.diary.editedSummary != nil
    }

    var body: some View {
        SheetBody {
            VStack(alignment: .leading, spacing: 8) {
                Text("For my next visit").font(.rounded(.title, .bold)).tracking(-0.6)
                Label(model.isDemo ? "Fictional diary · Draft" : "Private draft · Only on this iPhone",
                      systemImage: model.isDemo ? "doc.text" : "lock")
                    .font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
            }.padding(.horizontal, 2)
            if model.diary.watch != nil {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Breakfast comparison", isOn: $include).font(.rounded(.headline, .bold)).tint(Paint.action)
                        .accessibilityIdentifier("noteComparison")
                    if include {
                        Hairline()
                        TextField("Comparison", text: $summary, axis: .vertical)
                            .font(.body).lineSpacing(4).focused($writing)
                            .accessibilityIdentifier("noteSummary")
                        if summary != generated {
                            Button("Use latest calculation") { summary = generated }
                                .font(.rounded(.subheadline))
                        } else {
                            Label("Updates when the comparison changes", systemImage: "arrow.triangle.2.circlepath")
                                .font(.footnote).foregroundStyle(Paint.dim)
                        }
                        if stale, let previous = model.diary.editedSummary {
                            DisclosureGroup("Your earlier wording") {
                                Text(previous).font(.body).textSelection(.enabled).padding(.top, 8)
                            }.font(.rounded(.subheadline))
                        }
                    }
                }.surface()
            }
            if model.isDemo, model.diary.reviewRange != nil {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Range examples", isOn: $includeRange).font(.rounded(.headline, .bold)).tint(Paint.action)
                    if includeRange { Text(model.diary.rangeNote).font(.subheadline).lineSpacing(4) }
                }.surface()
            }
            VStack(alignment: .leading, spacing: 13) {
                Text("My questions").font(.rounded(.headline, .bold))
                TextField("What would I like to ask my team?", text: $notes, axis: .vertical)
                    .focused($writing).lineLimit(3...16)
                    .accessibilityIdentifier("visitQuestions")
            }.surface()
            Footnote("Saving keeps this draft in your diary. Nothing is sent to your care team.", icon: "lock")
        }
        .onAppear {
            guard !loaded else { return }
            include = model.diary.includeComparison || (prepare && model.diary.watch != nil)
            includeRange = model.diary.includeRange
            notes = model.diary.notes
            summary = stale ? generated : (model.diary.editedSummary ?? generated)
            loaded = true
        }
        .safeAreaInset(edge: .bottom) {
            Button("Save draft") {
                writing = false
                if model.change(nil, { diary in
                    diary.notes = notes
                    diary.includeComparison = include
                    diary.includeRange = includeRange
                    if include {
                        diary.editedSummary = summary == generated ? nil : summary
                        diary.summaryBasis = summary == generated ? nil : generated
                    }
                }) {
                    model.close()
                    model.toast("Visit note saved")
                }
            }
            .buttonStyle(ActionStyle()).accessibilityIdentifier("saveNote")
            .padding(.horizontal, 20).padding(.vertical, 10).background(Paint.canvas)
        }
        .sheetTitle("Visit note")
    }
}
