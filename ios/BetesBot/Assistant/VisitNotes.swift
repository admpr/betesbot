import SwiftUI

struct RangeDay: Identifiable {
    let day: Date
    let values: [Reading]
    let outliers: [Reading]
    let gaps: [(Date, Date)]
    var id: Date { day }
}

extension Diary {
    var rangeDays: [RangeDay] {
        guard demoDay != nil, let reviewRange else { return [] }
        let days = Dictionary(grouping: readings) { Calendar.current.startOfDay(for: $0.time) }
        return days.keys.sorted(by: >).compactMap { day in
            guard let samples = days[day] else { return nil }
            let outside = samples.filter { !reviewRange.contains($0.mmol) }
            let gaps = TraceWindow(day: day, samples: samples, hours: 24).gaps
            return RangeDay(day: day, values: samples, outliers: outside, gaps: gaps)
        }
    }

    var rangeNote: String {
        guard let range = reviewRange, demoDay != nil else { return "" }
        let context = rangeDays.filter { !$0.outliers.isEmpty || !$0.gaps.isEmpty }
        let examples = context.map { day -> String in
            let count = day.outliers.count
            let gaps = day.gaps.map { "\($0.0.clock)–\($0.1.clock)" }.joined(separator: ", ")
            let times = day.outliers.prefix(2).map { "\($0.mmol.oneDecimal) at \($0.time.clock)" }
            var line = "\(day.day.shortDay): \(count) outside"
            if !times.isEmpty { line += " (\(times.joined(separator: ", ")))" }
            if !gaps.isEmpty { line += ", gaps \(gaps)" }
            return line
        }
        let label = "Review of available readings against \(range.lowerBound.oneDecimal)–\(range.upperBound.oneDecimal) mmol/L."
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

struct RangeReviewScreen: View {
    @Environment(AppModel.self) private var model
    @State private var low = ""
    @State private var high = ""
    @State private var error: String?
    @FocusState private var editing: Bool

    var body: some View {
        SheetBody {
            if model.isDemo {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Review a range").font(.rounded(.title, .bold))
                    Text("Use the fictional person’s agreed range. I’ll flag dates to discuss, without suggesting treatment changes.")
                        .foregroundStyle(Paint.dim)
                }
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        bound("Lower", value: $low)
                        bound("Upper", value: $high)
                        Text("mmol/L").font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(Paint.orange) }
                    Button("Use demo values (\(4.0.oneDecimal)–\(8.0.oneDecimal))") {
                        low = 4.0.oneDecimal
                        high = 8.0.oneDecimal
                        editing = false
                    }
                    .font(.rounded(.subheadline)).accessibilityIdentifier("demoRange")
                    Button("Review readings") { review() }.buttonStyle(ActionStyle())
                        .accessibilityIdentifier("runReview")
                }.surface()
                if let range = model.diary.reviewRange {
                    let days = model.diary.rangeDays
                    let count = days.reduce(0) { $0 + $1.outliers.count }
                    Text("\(count) readings outside \(range.lowerBound.oneDecimal)–\(range.upperBound.oneDecimal) mmol/L")
                        .font(.rounded(.title3, .bold))
                    Footnote("Only the periods shown have readings. Other hours weren’t assessed.", icon: "clock")
                    if count >= 2 {
                        Button(model.diary.includeRange ? "Review in visit note" : "Add examples to visit note") {
                            if model.change(nil, { $0.includeRange = true }) { model.open(.notes) }
                        }.buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("rangeToNote")
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(days) { day in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(day.day.longDay).font(.rounded(.subheadline, .bold))
                                    Spacer()
                                    Text("\(day.outliers.count) outside").font(.rounded(.footnote))
                                }
                                if let first = day.values.first, let last = day.values.last {
                                    Text("\(first.time.clock) – \(last.time.clock) · \(day.values.count) readings")
                                        .font(.footnote).foregroundStyle(Paint.dim)
                                }
                                ForEach(day.gaps.indices, id: \.self) { i in
                                    Text("Gap · \(day.gaps[i].0.clock) – \(day.gaps[i].1.clock)").font(.footnote)
                                }
                            }
                            if day.id != days.last?.id { Hairline() }
                        }
                    }.surface()
                    Button("Turn off range review", role: .destructive) {
                        model.change { diary in
                            diary.reviewRange = nil
                            diary.includeRange = false
                        }
                    }.font(.rounded(.body))
                }
            }
        }
        .onAppear {
            if let range = model.diary.reviewRange {
                low = range.lowerBound.oneDecimal
                high = range.upperBound.oneDecimal
            }
        }
        .sheetTitle("Range review")
    }

    private func bound(_ name: String, value: Binding<String>) -> some View {
        TextField(name, text: value).keyboardType(.decimalPad).focused($editing)
            .padding(.horizontal, 12).frame(height: 44).background(Paint.inset, in: RoundedRectangle(cornerRadius: 13))
    }

    private func review() {
        guard let lower = Double(low.replacingOccurrences(of: ",", with: ".")),
              let upper = Double(high.replacingOccurrences(of: ",", with: ".")),
              lower.isFinite, upper.isFinite, lower > 0, upper > lower else {
            error = "Enter two positive numbers, with the smaller one first."
            return
        }
        error = nil
        editing = false
        model.change { diary in
            if diary.reviewRange != lower...upper { diary.includeRange = false }
            diary.reviewRange = lower...upper
        }
    }
}
