import SwiftUI

struct ComparisonCard: View {
    let report: Comparison
    var previous: Comparison?
    var highlight: String?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.dynamicTypeSize) private var type
    @State private var entered = false

    private var scale: Double {
        let changes = (report.included + (previous?.included ?? [])).compactMap(\.change)
        return max(0.5, changes.map(abs).max() ?? 1)
    }

    private var containsNegative: Bool {
        (report.included + (previous?.included ?? [])).contains { ($0.change ?? 0) < 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Median change").font(.rounded(.headline, .bold))
                Spacer()
                Text("2 hours · mmol/L").font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
            }
            group(.breakfastFirst, color: Paint.blue, symbol: "fork.knife")
            group(.workoutFirst, color: Paint.green, symbol: "dumbbell.fill")
            Hairline()
            HStack(spacing: 5) {
                Image(systemName: "circle.fill").font(.system(size: 6))
                Text("One morning")
                Spacer(minLength: 4)
                RoundedRectangle(cornerRadius: 2).frame(width: 3, height: 13)
                Text("Median")
                if let highlight, report.included.contains(where: { $0.id == highlight }) {
                    Spacer(minLength: 4)
                    Image(systemName: "circle.circle.fill").font(.system(size: 11))
                    Text("New")
                }
            }
            .font(.rounded(.caption, .medium)).foregroundStyle(Paint.dim)
            .accessibilityHidden(true)
        }
        .surface()
        .onAppear {
            if reducedMotion { entered = true }
            else { withAnimation(.easeOut(duration: 0.5)) { entered = true } }
        }
        .accessibilityIdentifier("comparison.card")
    }

    private func group(_ order: Morning.Outcome, color: Color, symbol: String) -> some View {
        let mornings = report.mornings.filter { $0.outcome == order }
        let count = mornings.count
        let now = report.median(for: order)
        let old = previous?.median(for: order)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(color)
                Text(order.rawValue).font(.rounded(.subheadline, .semibold))
                Text("(\(count))").font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
                Spacer(minLength: 0)
                if !type.isAccessibilitySize, let old, old != now {
                    Text(old.change).font(.rounded(.subheadline, .medium)).foregroundStyle(Paint.dim)
                    Image(systemName: "arrow.right").font(.caption2.weight(.bold)).foregroundStyle(Paint.dim)
                }
                Text(now?.change ?? "—")
                    .font(.rounded(.title3, .bold)).monospacedDigit()
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
                    .accessibilityIdentifier(order == .breakfastFirst ? "median.breakfast" : "median.workout")
            }
            .minimumScaleFactor(0.78)
            GeometryReader { proxy in
                let width = max(1, proxy.size.width - 22)
                let x: (Double) -> CGFloat = { value in
                    let fraction = containsNegative ? 0.5 + 0.5 * value / scale : value / scale
                    return 11 + width * min(1, max(0, fraction))
                }
                let zero = x(0)
                let current = now.flatMap { value in entered ? x(value) : old.map(x) } ?? zero
                ZStack(alignment: .leading) {
                    Capsule().fill(Paint.inset).frame(height: 8).offset(x: 0)
                    if containsNegative {
                        Rectangle().fill(Paint.faint.opacity(0.5)).frame(width: 1, height: 19).offset(x: zero)
                    }
                    if now != nil {
                        Capsule().fill(color.opacity(0.23))
                            .frame(width: max(1, abs(current - zero)), height: 8)
                            .offset(x: min(zero, current))
                        ForEach(mornings) { morning in
                            let new = morning.id == highlight
                            let position = x(morning.change ?? 0)
                            Circle().fill(color).frame(width: 8, height: 8)
                                .overlay(Circle().strokeBorder(Paint.paper, lineWidth: 1))
                                .overlay { if new { Circle().stroke(color, lineWidth: 1.6).frame(width: 14, height: 14) } }
                                .offset(x: position - 4)
                                .opacity(new && !entered ? 0 : 1)
                        }
                        RoundedRectangle(cornerRadius: 2).fill(color)
                            .frame(width: 4, height: 21)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(color, lineWidth: 0.5))
                            .offset(x: current - 2)
                    }
                }
                .frame(height: 22)
            }
            .frame(height: 22)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(order.rawValue), \(count) mornings, median \(now?.change ?? "unavailable") millimoles per liter. Individual changes: \(mornings.compactMap { $0.change?.change }.joined(separator: ", ")).")
    }
}

struct ReadingPair: View {
    let start: Reading
    let finish: Reading
    var body: some View {
        HStack(spacing: 10) {
            value(start)
            Spacer(minLength: 0)
            Image(systemName: "arrow.right").font(.caption.weight(.bold)).foregroundStyle(Paint.faint)
            Spacer(minLength: 0)
            value(finish)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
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
                        model.open(.timing(morning.id))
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
