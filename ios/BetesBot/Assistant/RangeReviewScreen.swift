import SwiftUI

struct RangeReviewScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    @State private var low = ""
    @State private var high = ""
    @State private var error: String?
    @State private var adjusting = false
    @FocusState private var editing: Bool

    var body: some View {
        SheetBody {
            if let range = model.diary.reviewRange, model.isDemo, !adjusting {
                results(range)
            } else {
                form
            }
        }
        .sheetTitle(model.isDemo ? "Range review" : "Chart colors")
        .primaryAction(!(model.diary.reviewRange != nil && model.isDemo && !adjusting)) {
            Button(model.isDemo ? "Review readings" : "Use chart colors") { review() }.buttonStyle(ActionStyle())
                .disabled(low.isEmpty || high.isEmpty).accessibilityIdentifier("runReview")
        }
        .onAppear {
            if !model.isDemo, let range = model.diary.chartRange {
                low = range.lowerBound.compact
                high = range.upperBound.compact
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(model.isDemo ? "Demo range" : "Your range").font(.rounded(.title, .bold)).tracking(-0.65)
            Text(model.isDemo ? "Choose a range to explore the fictional readings." :
                 "Use the range agreed with your care team.")
                .foregroundStyle(Paint.dim)
            VStack(alignment: .leading, spacing: 16) {
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                      : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    bound("Lower", value: $low)
                    if !type.isAccessibilitySize { Text("–").foregroundStyle(Paint.dim) }
                    bound("Upper", value: $high)
                    Text("mmol/L").font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
                }
                if let error { Text(error).font(.footnote).foregroundStyle(Paint.orange) }
                if model.isDemo && low.isEmpty && high.isEmpty {
                    Button("Use demo values (\(4.0.oneDecimal)–\(8.0.oneDecimal))") {
                        low = 4.0.oneDecimal
                        high = 8.0.oneDecimal
                        error = nil
                        editing = false
                    }
                    .font(.rounded(.subheadline)).foregroundStyle(Paint.tint).frame(minHeight: 44)
                    .padding(.vertical, -7).accessibilityIdentifier("demoRange")
                }
            }.surface()
            if !model.isDemo {
                Footnote("Only saved readings change color. No alarms are set.", icon: "paintpalette")
                if model.diary.displayRange != nil {
                    Button("Use neutral colors") {
                        if model.change(nil, { $0.displayRange = nil }) { model.back() }
                    }.font(.rounded(.subheadline)).frame(minHeight: 44)
                        .accessibilityIdentifier("disableRange")
                }
            }
        }
    }

    @ViewBuilder private func results(_ range: ClosedRange<Double>) -> some View {
        let days = model.diary.rangeDays
        let counts = RangeCounts(days: days, range: range)
        VStack(alignment: .leading, spacing: 14) {
            Text("\(counts.outside) \(counts.outside == 1 ? "reading" : "readings") outside")
                .font(.rounded(.title, .bold)).tracking(-0.6)
            Button {
                low = range.lowerBound.compact
                high = range.upperBound.compact
                adjusting = true
            } label: {
                Label("\(range.lowerBound.compact)–\(range.upperBound.compact) mmol/L · Demo", systemImage: "pencil")
                    .font(.rounded(.subheadline)).foregroundStyle(Paint.tint).frame(minHeight: 44)
            }.padding(.vertical, -10).accessibilityIdentifier("changeRange")
            RangeBar(counts: counts)
        }.surface()
        if counts.outside >= 2 {
            Button(model.diary.includeRange ? "Review in visit note" : "Add examples to visit note") {
                if model.change(nil, { $0.includeRange = true }) { model.open(.notes) }
            }.buttonStyle(ActionStyle()).accessibilityIdentifier("rangeToNote")
        }
        VStack(alignment: .leading, spacing: 12) {
            ForEach(days) { day in
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                                                      : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(day.day.longDay).font(.rounded(.subheadline, .bold))
                        if let first = day.values.first, let last = day.values.last {
                            Text("\(first.time.clock) – \(last.time.clock)").monospacedDigit()
                                .font(.footnote).foregroundStyle(Paint.dim)
                        }
                        if day.conflicts > 0 {
                            Text("\(day.conflicts) conflicting times excluded").font(.footnote)
                        }
                        ForEach(day.gaps.indices, id: \.self) { i in
                            Text("Gap · \(day.gaps[i].0.clock) – \(day.gaps[i].1.clock)").font(.footnote)
                        }
                    }
                    if !type.isAccessibilitySize { Spacer(minLength: 0) }
                    Text("\(day.outliers.count) of \(day.values.count) outside")
                        .font(.rounded(.footnote, .semibold)).foregroundStyle(Paint.dim)
                }
                .accessibilityElement(children: .combine)
                if day.id != days.last?.id { Hairline() }
            }
        }.surface()
        Footnote("Gaps and conflicting readings are excluded.", icon: "clock")
        Button("Turn off range review", role: .destructive) {
            if model.change(nil, { diary in
                diary.reviewRange = nil
                diary.includeRange = false
            }) {
                low = ""
                high = ""
            }
        }.font(.rounded(.subheadline)).frame(minHeight: 44).accessibilityIdentifier("disableRange")
    }

    private func bound(_ name: String, value: Binding<String>) -> some View {
        TextField(name, text: value).keyboardType(.decimalPad).focused($editing)
            .padding(.horizontal, 12).frame(height: 44).background(Paint.inset, in: RoundedRectangle(cornerRadius: 13))
            .accessibilityLabel(name).accessibilityIdentifier("range.\(name)")
    }

    private func review() {
        guard let lower = low.diaryNumber, let upper = high.diaryNumber,
              lower > 0, upper > lower else {
            error = "Enter two positive numbers, with the smaller one first."
            return
        }
        error = nil
        editing = false
        if !model.isDemo {
            if model.change(nil, { $0.displayRange = lower...upper }) { model.back() }
            return
        }
        if model.change(nil, { diary in
            if diary.reviewRange != lower...upper { diary.includeRange = false }
            diary.reviewRange = lower...upper
        }) { adjusting = false }
    }
}

struct RangeCounts: Equatable {
    let below: Int
    let within: Int
    let above: Int
    var outside: Int { below + above }
    var total: Int { within + outside }

    init(days: [RangeDay], range: ClosedRange<Double>) {
        let samples = days.flatMap(\.values)
        below = samples.filter { $0.mmol < range.lowerBound }.count
        above = samples.filter { $0.mmol > range.upperBound }.count
        within = samples.count - below - above
    }
}

private struct RangeBar: View {
    let counts: RangeCounts
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { proxy in
                let unit = proxy.size.width / CGFloat(max(1, counts.total))
                HStack(spacing: 0) {
                    Paint.violet.frame(width: unit * CGFloat(counts.below))
                    Paint.green.frame(width: unit * CGFloat(counts.within))
                    Paint.orange.frame(width: unit * CGFloat(counts.above))
                }.clipShape(Capsule())
            }.frame(height: 12).accessibilityHidden(true)
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                  : AnyLayout(HStackLayout(spacing: 7))
            layout {
                count(counts.below, label: "Below", color: Paint.violet)
                if !type.isAccessibilitySize { Spacer(minLength: 0) }
                count(counts.within, label: "Within", color: Paint.green)
                if !type.isAccessibilitySize { Spacer(minLength: 0) }
                count(counts.above, label: "Above", color: Paint.orange)
            }
        }
    }

    private func count(_ value: Int, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(value)").font(.rounded(.headline, .bold)).monospacedDigit()
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label).font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
            }
        }.accessibilityElement(children: .combine)
    }
}
