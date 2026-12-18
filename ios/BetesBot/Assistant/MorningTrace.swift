import SwiftUI

/// The two measured endpoints move on the same six-hour trace when a time is corrected.
struct MorningTrace: View {
    let morning: Morning
    let start: Reading
    let finish: Reading
    let samples: [Reading]
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false

    private var color: Color { morning.outcome == .workoutFirst ? Paint.green : Paint.blue }

    var body: some View {
        let afterTraining = morning.workout?.workoutEnd?.offset(minutes: 180) ?? finish.time
        let end = max(finish.time, min(afterTraining, start.time.offset(minutes: 360)))
        let window = TraceWindow(day: morning.time, samples: samples, hours: 6, focus: end)
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                                             : AnyLayout(HStackLayout(alignment: .center, spacing: 6))
        VStack(alignment: .leading, spacing: 9) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(morning.outcome.rawValue).font(.rounded(.headline, .bold))
                    Text(morning.time.shortDay).font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
                }
                if !type.isAccessibilitySize { Spacer(minLength: 0) }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text((morning.change ?? 0).change)
                        .font(.rounded(.title2, .bold)).monospacedDigit().foregroundStyle(color)
                    Text("mmol/L").font(.rounded(.caption, .medium)).foregroundStyle(Paint.dim)
                }
            }
            graph(window).frame(height: 65).accessibilityHidden(true)
            layout {
                endpoint(start)
                if !type.isAccessibilitySize {
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.right").font(.caption.weight(.bold)).foregroundStyle(Paint.faint)
                    Spacer(minLength: 0)
                }
                endpoint(finish)
            }
        }
        .surface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(morning.time.longDay). \(morning.outcome.rawValue). \(start.mmol.oneDecimal) at \(start.time.clock), \(finish.mmol.oneDecimal) at \(finish.time.clock). Two-hour change \((morning.change ?? 0).change) millimoles per liter.")
        .accessibilityIdentifier("confirmedTrace")
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { entered = true }
        }
    }

    private func endpoint(_ sample: Reading) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(sample.time.clock).foregroundStyle(Paint.dim).font(.rounded(.footnote, .medium))
            Text(sample.mmol.oneDecimal).font(.rounded(.body, .bold))
        }.monospacedDigit()
    }

    private func graph(_ window: TraceWindow) -> some View {
        Canvas { context, size in
            let width = max(1, size.width - 12)
            let height = max(1, size.height - 12)
            context.translateBy(x: 6, y: 6)
            let left = window.x(start.time, width: width)
            let right = window.x(finish.time, width: width)
            let interval = CGRect(x: left, y: -4, width: max(0, right - left), height: height + 8)
            func point(_ item: Reading) -> CGPoint {
                CGPoint(x: window.x(item.time, width: width), y: window.y(item.mmol, height: height))
            }
            let segments = window.pieces.filter { $0.count > 1 }.map { Path.glucoseCurve($0.map(point)) }
            let base = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            for path in segments { context.stroke(path, with: .color(Paint.faint.opacity(0.39)), style: base) }
            context.fill(Path(roundedRect: interval, cornerRadius: 9),
                         with: .linearGradient(Gradient(colors: [color.opacity(0.16), color.opacity(0.04)]),
                                               startPoint: .zero, endPoint: CGPoint(x: 0, y: height)))
            var selected = context
            selected.clip(to: Path(interval))
            for path in segments {
                selected.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            }
            for item in [start, finish] {
                let p = point(item)
                var rule = Path()
                rule.move(to: CGPoint(x: p.x, y: p.y))
                rule.addLine(to: CGPoint(x: p.x, y: height + 4))
                context.stroke(rule, with: .color(color.opacity(0.58)), style: StrokeStyle(lineWidth: 1.3, dash: [2, 2]))
                let circle = Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9))
                context.stroke(circle, with: .color(Paint.paper), lineWidth: 3.5)
                context.fill(circle, with: .color(color))
            }
        }
        .opacity(entered ? 1 : 0)
    }
}
