import SwiftUI

struct ComparisonCard: View {
    let report: Comparison
    var previous: Comparison?
    var highlight: String?
    var review: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.dynamicTypeSize) private var type
    @State private var entered = false
    @State private var expanded: Morning.Outcome?

    private var scale: Double {
        let changes = (report.included + (previous?.included ?? [])).compactMap(\.change)
        return max(0.5, changes.map(abs).max() ?? 1)
    }

    private var containsNegative: Bool {
        (report.included + (previous?.included ?? [])).contains { ($0.change ?? 0) < 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            let header = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                 : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            header {
                Text("Median change").font(.rounded(.headline, .bold))
                if !type.isAccessibilitySize { Spacer() }
                Text("2 hours · mmol/L").font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
            }
            group(.breakfastFirst, color: Paint.blue, symbol: "fork.knife")
            group(.workoutFirst, color: Paint.green, symbol: "dumbbell.fill")
            Hairline()
            let legend = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                                                 : AnyLayout(HStackLayout(spacing: 5))
            legend {
                HStack(spacing: 5) {
                    Image(systemName: "circle.fill").font(.system(size: 6))
                    Text("One morning")
                }
                if !type.isAccessibilitySize { Spacer(minLength: 4) }
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).frame(width: 3, height: 13)
                    Text("Median")
                }
                if let highlight, report.included.contains(where: { $0.id == highlight }) {
                    if !type.isAccessibilitySize { Spacer(minLength: 4) }
                    HStack(spacing: 5) {
                        Image(systemName: "circle.circle.fill").font(.system(size: 11))
                        Text("New")
                    }
                }
            }
            .font(.rounded(.caption, .medium)).foregroundStyle(Paint.dim)
            .accessibilityHidden(true)
            if let review {
                Hairline()
                Button(action: review) {
                    HStack(spacing: 10) {
                        Text(report.excluded.isEmpty
                             ? "\(report.included.count) \(report.included.count == 1 ? "morning" : "mornings") included"
                             : "\(report.included.count) included · \(report.excluded.count) left out")
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.right")
                    }
                    .font(.rounded(.subheadline, .semibold)).foregroundStyle(Paint.tint)
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(TouchStyle()).padding(.vertical, -10)
                .accessibilityHint("Review the individual mornings")
                .accessibilityIdentifier("viewEvidence")
            }
        }
        .surface()
        .onAppear {
            if reducedMotion { entered = true }
            else { withAnimation(.easeOut(duration: 0.5)) { entered = true } }
        }
    }

    private func group(_ order: Morning.Outcome, color: Color, symbol: String) -> some View {
        let mornings = report.orderedMornings(for: order)
        let count = mornings.count
        let now = report.median(for: order)
        let old = previous?.median(for: order)
        let open = expanded == order
        let breakfast = order == .breakfastFirst
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(reducedMotion ? nil : .snappy(duration: 0.26)) {
                    expanded = open ? nil : order
                }
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    let line = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                                                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 4))
                    line {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(color)
                            Text(order.rawValue).font(.rounded(.subheadline, .semibold))
                            Text("(\(count))").font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
                            if count > 0 {
                                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                                    .rotationEffect(.degrees(open ? 180 : 0)).foregroundStyle(Paint.dim)
                            }
                        }
                        if !type.isAccessibilitySize { Spacer(minLength: 0) }
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            if let old, old != now {
                                Text(old.change).font(.rounded(.subheadline, .medium)).foregroundStyle(Paint.dim)
                                Image(systemName: "arrow.right").font(.caption2.weight(.bold)).foregroundStyle(Paint.dim)
                            }
                            Text(now?.change ?? "—")
                                .font(.rounded(.title3, .bold)).monospacedDigit()
                                .foregroundStyle(color)
                                .contentTransition(.numericText())
                        }
                    }.minimumScaleFactor(0.82)
                    distribution(mornings, color: color, now: now, old: old)
                }
                .multilineTextAlignment(.leading).contentShape(.rect)
            }
            .buttonStyle(TouchStyle())
            .disabled(mornings.isEmpty)
            .accessibilityLabel("\(order.rawValue), \(count) mornings, median \(now?.change ?? "unavailable") millimoles per liter.")
            .accessibilityHint(open ? "Hide the calculation" : "Show the individual changes used for this median")
            .accessibilityIdentifier(breakfast ? "median.breakfast" : "median.workout")
            if open, let now, !mornings.isEmpty {
                calculation(mornings, median: now, color: color)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func calculation(_ mornings: [Morning], median: Double, color: Color) -> some View {
        let middle = mornings.count / 2
        let lower = (mornings.count - 1) / 2
        return VStack(alignment: .leading, spacing: 9) {
            Text("Smallest to largest change").font(.rounded(.caption, .semibold)).foregroundStyle(Paint.dim)
            ForEach(mornings.indices, id: \.self) { i in
                let morning = mornings[i]
                let selected = i == middle || i == lower
                let line = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                                                    : AnyLayout(HStackLayout(spacing: 10))
                line {
                    Text(morning.time.shortDay).font(.rounded(.footnote, .medium))
                    if !type.isAccessibilitySize { Spacer(minLength: 0) }
                    if let start = morning.start, let end = morning.end {
                        Text("\(start.mmol.oneDecimal) → \(end.mmol.oneDecimal)")
                            .font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
                    }
                    if !type.isAccessibilitySize { Spacer(minLength: 0) }
                    Text(morning.change?.change ?? "—").font(.rounded(.subheadline, .bold))
                }
                .monospacedDigit().foregroundStyle(selected ? color : Paint.ink)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? color.opacity(0.11) : Paint.inset.opacity(0.5), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityElement(children: .combine)
            }
            if lower == middle {
                Text(mornings.count == 1 ? "One morning so far. Its change is the median." :
                     "The middle change is \(median.change) mmol/L.")
                    .font(.footnote).foregroundStyle(Paint.dim)
            } else if let a = mornings[lower].change, let b = mornings[middle].change {
                Text("The middle changes, \(a.change) and \(b.change), average \(median.change) mmol/L.")
                    .font(.footnote).foregroundStyle(Paint.dim)
            }
        }
    }

    private func distribution(_ mornings: [Morning], color: Color, now: Double?, old: Double?) -> some View {
        let negative = containsNegative
        let upper = scale
        return GeometryReader { proxy in
            let width = max(1, proxy.size.width - 22)
            let x: (Double) -> CGFloat = { value in
                let fraction = negative ? 0.5 + 0.5 * value / upper : value / upper
                return 11 + width * min(1, max(0, fraction))
            }
            let zero = x(0)
            let current = now.flatMap { value in entered ? x(value) : old.map(x) } ?? zero
            ZStack(alignment: .leading) {
                Capsule().fill(Paint.inset).frame(height: 8).offset(x: 0)
                if negative {
                    Rectangle().fill(Paint.faint.opacity(0.5)).frame(width: 1, height: 19).offset(x: zero)
                }
                if now != nil {
                    Capsule().fill(color.opacity(0.23))
                        .frame(width: max(1, abs(current - zero)), height: 8)
                        .offset(x: min(zero, current))
                    RoundedRectangle(cornerRadius: 2).fill(color)
                        .frame(width: 4, height: 22)
                        .offset(x: current - 2)
                    ForEach(mornings) { morning in
                        let new = morning.id == highlight
                        let position = x(morning.change ?? 0)
                        Circle().fill(color).frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(Paint.paper, lineWidth: 1.4))
                            .overlay { if new { Circle().stroke(color, lineWidth: 1.6).frame(width: 14, height: 14) } }
                            .offset(x: position - 4.5)
                            .opacity(new && !entered ? 0 : 1)
                    }
                }
            }
            .frame(height: 22)
        }
        .frame(height: 22)
    }
}

struct ReadingPair: View {
    let start: Reading
    let finish: Reading
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                                             : AnyLayout(HStackLayout(spacing: 10))
        layout {
            value(start)
            if !type.isAccessibilitySize {
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").font(.caption.weight(.bold)).foregroundStyle(Paint.faint)
                Spacer(minLength: 0)
            }
            value(finish)
            if type.isAccessibilitySize { Hairline() } else { Spacer(minLength: 0) }
            VStack(alignment: type.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
                Text((finish.mmol - start.mmol).change).font(.rounded(.title2, .bold)).foregroundStyle(Paint.tint)
                Text("mmol/L").font(.footnote).foregroundStyle(Paint.dim)
            }
        }
    }

    private func value(_ sample: Reading) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(sample.mmol.oneDecimal).font(.rounded(.title2, .bold))
            Text(sample.time.clock).font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
        }
    }
}

struct MorningRows: View {
    @Environment(AppModel.self) private var model
    let mornings: [Morning]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(mornings) { morning in
                if morning.id != mornings.first?.id { Hairline() }
                Button {
                    if morning.outcome == .timeNeeded && model.diary.watch?.status == .active {
                        model.openTiming(morning.id)
                    } else { model.open(.record(morning.id)) }
                } label: {
                    HStack(spacing: 12) {
                        let isFirst = morning.outcome == .breakfastFirst
                        TileIcon(symbol: morning.outcome.counted ? (isFirst ? "fork.knife" : "dumbbell.fill") : "minus.circle",
                                 color: morning.outcome.counted ? (isFirst ? Paint.tint : Paint.green) : Paint.dim,
                                 background: morning.outcome.counted ? (isFirst ? Paint.sky : Paint.mint) : Paint.inset, size: 38)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(morning.time.longDay).font(.rounded(.subheadline, .bold))
                            Text(morning.outcome.rawValue).font(.footnote).foregroundStyle(Paint.dim)
                        }
                        Spacer(minLength: 0)
                        if let change = morning.change {
                            Text(change.change).font(.rounded(.headline, .bold)).monospacedDigit()
                        }
                        Forward()
                    }
                    .padding(.vertical, 12).contentShape(.rect).multilineTextAlignment(.leading)
                }
                .buttonStyle(TouchStyle())
                .accessibilityIdentifier("morning.\(morning.id)")
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 2)
        .background(Paint.paper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
