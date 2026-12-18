import SwiftUI

/// Places the user's answer against the recorded workout. No glucose values or inferred eating times.
struct BreakfastTimeline: View {
    let start: Date
    let finish: Date
    let saved: Date
    let proposed: Date?
    let unknown: Bool
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if type.isAccessibilitySize {
                Label("Workout · \(start.clock) – \(finish.clock)", systemImage: "dumbbell.fill")
                    .foregroundStyle(Paint.green).font(.rounded(.subheadline))
                if let proposed {
                    Label("Breakfast · \(proposed.clock)", systemImage: "fork.knife")
                        .foregroundStyle(Paint.orange).font(.rounded(.subheadline))
                }
            } else {
                timeline
            }
        }
        .surface(radius: 22, padding: 14)
    }

    private var timeline: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let marker = proposed ?? saved
            let first = min(start.offset(minutes: -35), marker.offset(minutes: -17))
            let last = max(finish.offset(minutes: 42), marker.offset(minutes: 17))
            let x: (Date) -> CGFloat = { instant in
                width * instant.timeIntervalSince(first) / max(1, last.timeIntervalSince(first))
            }
            let left = x(start)
            let right = x(finish)
            let mid = (left + right) / 2
            let span = right - left
            let accent = proposed != nil ? Paint.orange : Paint.dim
            ZStack(alignment: .topLeading) {
                Capsule().fill(Paint.line).frame(height: 2).offset(y: 44)
                ForEach(0..<25, id: \.self) { i in
                    Capsule().fill(Paint.faint.opacity(0.33))
                        .frame(width: 1, height: i.isMultiple(of: 4) ? 11 : 5)
                        .position(x: width * CGFloat(i) / 24, y: 45)
                }
                Capsule().fill(Paint.mint).frame(width: max(4, span), height: 27)
                    .position(x: mid, y: 45)
                let overlaps = marker >= start && marker <= finish && !unknown
                HStack(spacing: 5) {
                    Image(systemName: "dumbbell.fill")
                    Text("Workout")
                }
                .font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(Paint.green)
                .fixedSize().position(x: mid, y: !overlaps && span >= 93 ? 45 : 70)
                if span >= 78 && !overlaps {
                    ForEach([start, finish], id: \.self) { date in
                        Text(date.clock).font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit().foregroundStyle(Paint.dim)
                            .position(x: x(date), y: 70)
                    }
                } else {
                    Text("\(start.clock) – \(finish.clock)")
                        .font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(Paint.dim)
                        .position(x: min(width - 54, max(54, mid)), y: 84)
                }
                if !unknown {
                    HStack(spacing: 5) {
                        Image(systemName: proposed == nil ? "clock" : "fork.knife").font(.caption.weight(.bold))
                        Text(proposed == nil ? "Saved" : marker.clock)
                            .font(.system(size: 13, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                    .fixedSize().foregroundStyle(accent)
                    .padding(.horizontal, 10).frame(height: 25)
                    .background(proposed == nil ? Paint.inset : Paint.apricot, in: Capsule())
                    .position(x: min(width - 42, max(42, x(marker))), y: 12.5)
                    Rectangle().fill(accent.opacity(0.6)).frame(width: 1.5, height: 15)
                        .position(x: x(marker), y: 33)
                    Circle().fill(accent).frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(Paint.paper, lineWidth: 2))
                        .position(x: x(marker), y: 45)
                }
            }
        }
        .frame(height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Workout from \(start.clock) to \(finish.clock).")
        .accessibilityValue(unknown ? "Meal time unknown." : proposed.map { "Breakfast at \($0.clock)." } ?? "Entry saved at \(saved.clock).")
        .animation(reducedMotion ? nil : .snappy(duration: 0.32), value: proposed)
    }
}
