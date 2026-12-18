import SwiftUI

enum TraceSelection: Equatable {
    case reading(Reading)
    case missing(Date)
    case conflict(Date)

    var time: Date {
        switch self {
        case .reading(let item): item.time
        case .missing(let time), .conflict(let time): time
        }
    }

    var label: String {
        switch self {
        case .reading(let item): "\(item.time.clock), \(item.mmol.oneDecimal) millimoles per liter"
        case .missing(let time): "\(time.clock), no reading here"
        case .conflict(let time): "\(time.clock), readings disagree"
        }
    }
}

struct TraceWindow {
    let start: Date
    let end: Date
    let samples: [Reading]
    let conflicts: Set<Date>
    let low: Double
    let high: Double
    let ticks: [Double]

    init(day: Date, samples: [Reading], hours: Int, focus: Date? = nil, calendar: Calendar = .current) {
        let midnight = calendar.startOfDay(for: day)
        let tomorrow = midnight.shifted(days: 1, calendar: calendar)
        let span = Double(hours) * 3600
        let latest = focus ?? samples.last?.time ?? tomorrow
        let stop = min(tomorrow, max(midnight.addingTimeInterval(span), latest))
        let begin = hours == 24 ? midnight : max(midnight, stop.addingTimeInterval(-span))
        start = begin
        end = hours == 24 ? tomorrow : stop
        let range = begin...end
        let selected = samples.filter { range.contains($0.time) }.sorted(by: Reading.ordered)
        self.samples = selected
        let duplicates = Dictionary(grouping: selected, by: \.time).filter { $0.value.count > 1 }
        conflicts = Set(duplicates.compactMap { date, readings in
            readings.contains(where: { $0.mmol != readings.first?.mmol }) ? date : nil
        })
        let smallest = selected.map(\.mmol).min() ?? 4
        let largest = selected.map(\.mmol).max() ?? 10
        let step = max(2, ceil((largest - smallest + 1) / 4))
        let first = max(0, floor((min(4, smallest) - 0.05) / step) * step)
        let bottom = smallest >= 4 ? 4.0 : first
        let top = bottom + step * max(3, ceil((largest - bottom + 0.35) / step))
        ticks = Array(stride(from: bottom, through: top, by: step))
        low = bottom - step * 0.25
        high = top + step * 0.25
    }

    var duration: TimeInterval { max(1, end.timeIntervalSince(start)) }
    func x(_ date: Date, width: CGFloat) -> CGFloat { date.timeIntervalSince(start) / duration * width }
    func y(_ value: Double, height: CGFloat) -> CGFloat { (high - value) / (high - low) * height }

    func selection(near date: Date) -> TraceSelection {
        let target = min(end, max(start, date))
        guard let item = samples.min(by: { abs($0.time.timeIntervalSince(target)) < abs($1.time.timeIntervalSince(target)) }),
              abs(item.time.timeIntervalSince(target)) <= 600 else { return .missing(target) }
        if conflicts.contains(item.time) { return .conflict(item.time) }
        return .reading(item)
    }

    func nearest(to date: Date) -> Reading? {
        if case .reading(let item) = selection(near: date) { return item }
        return nil
    }

    var pieces: [[Reading]] {
        var segments: [[Reading]] = []
        var skipConnection = false
        for point in samples {
            if conflicts.contains(point.time) {
                skipConnection = true
                continue
            }
            if let last = segments.last?.last, last.time == point.time { continue }
            if let last = segments.last?.last, !skipConnection, point.time.timeIntervalSince(last.time) <= 1200 {
                segments[segments.count - 1].append(point)
            } else {
                segments.append([point])
            }
            skipConnection = false
        }
        return segments
    }

    var gaps: [(Date, Date)] {
        zip(samples, samples.dropFirst()).compactMap { a, b in
            b.time.timeIntervalSince(a.time) > 1200 ? (a.time, b.time) : nil
        }
    }
}

struct GlucosePlot: View {
    let window: TraceWindow
    var entries: [Entry] = []
    var focus: ClosedRange<Date>?
    var height: CGFloat = 142
    var summary = false
    var range: ClosedRange<Double>?
    var selected: TraceSelection?
    var onInspect: ((TraceSelection) -> Void)?
    /// When set, the line runs from the left edge to the right edge, and the labels keep these insets from the edges.
    var edgeInsets: EdgeInsets?

    private var grid: [Double] {
        guard summary, let first = window.ticks.first, let last = window.ticks.last else { return window.ticks }
        return [first, (first + last) / 2, last]
    }

    private func ink(_ value: Double) -> Color {
        range.map { GlucoseZone(value, range: $0).ink } ?? Paint.blue
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width - (edgeInsets == nil ? 30 : 0))
            let leading = edgeInsets?.leading ?? 0
            let trailing = edgeInsets?.trailing ?? 0
            let x: (Date) -> CGFloat = { window.x($0, width: width) }
            let y: (Double) -> CGFloat = { window.y($0, height: height) }
            ZStack(alignment: .topLeading) {
                ForEach(grid, id: \.self) { value in
                    Text(value.compact)
                        .font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(Paint.faint)
                        .position(x: edgeInsets == nil ? width + 20 : width - trailing - 8, y: y(value) - (edgeInsets == nil ? 0 : 8))
                }
                Canvas { context, _ in
                    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
                    context.translateBy(x: 10, y: 0)
                    context.clip(to: Path(bounds.insetBy(dx: -10, dy: -7)))
                    if let range, !summary, focus == nil {
                        let band = CGRect(x: 0, y: y(range.upperBound), width: width,
                                          height: y(range.lowerBound) - y(range.upperBound)).intersection(bounds)
                        if !band.isNull {
                            context.fill(Path(band), with: .color(GlucoseZone.within.ink.opacity(0.07)))
                        }
                    }
                    if let focus {
                        let rect = CGRect(x: x(focus.lowerBound), y: 0,
                                          width: x(focus.upperBound) - x(focus.lowerBound), height: height)
                        context.fill(Path(roundedRect: rect, cornerRadius: 9), with: .color(Paint.blue.opacity(0.085)))
                    }
                    for value in grid {
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: y(value)))
                        path.addLine(to: CGPoint(x: width, y: y(value)))
                        context.stroke(path, with: .color(Paint.line), style: StrokeStyle(lineWidth: 0.85, dash: [3, 4]))
                    }
                    for piece in window.pieces {
                        let points = piece.map { CGPoint(x: x($0.time), y: y($0.mmol)) }
                        guard let first = points.first, let last = points.last else { continue }
                        if points.count == 1 {
                            dot(in: &context, at: first, radius: 2.8, color: ink(piece[0].mmol))
                            continue
                        }
                        let line = Path.glucoseCurve(points)
                        var area = line
                        area.addLine(to: CGPoint(x: last.x, y: height))
                        area.addLine(to: CGPoint(x: first.x, y: height))
                        area.closeSubpath()
                        let fill = range == nil ? Paint.blue : Paint.faint
                        context.fill(area, with: .linearGradient(
                            Gradient(colors: [fill.opacity(0.21), fill.opacity(0.065), fill.opacity(0)]),
                            startPoint: .zero, endPoint: CGPoint(x: 0, y: height)))
                        let style = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
                        context.stroke(line, with: .color(range == nil ? Paint.blue : GlucoseZone.within.ink), style: style)
                        if let range {
                            let upper = min(height + 6, max(-6, y(range.upperBound)))
                            let lower = min(height + 6, max(-6, y(range.lowerBound)))
                            var above = context
                            above.clip(to: Path(CGRect(x: -4, y: -6, width: width + 8, height: upper + 6)))
                            above.stroke(line, with: .color(GlucoseZone.above.ink), style: style)
                            var below = context
                            below.clip(to: Path(CGRect(x: -4, y: lower, width: width + 8, height: height + 6 - lower)))
                            below.stroke(line, with: .color(GlucoseZone.below.ink), style: style)
                        }
                    }
                    if let focus {
                        for date in [focus.lowerBound, focus.upperBound] {
                            if let nearest = window.nearest(to: date),
                               abs(nearest.time.timeIntervalSince(date)) <= 450 {
                                cursor(in: &context, point: CGPoint(x: x(nearest.time), y: y(nearest.mmol)))
                            }
                        }
                    } else if let last = window.samples.last, !window.conflicts.contains(last.time), selected == nil {
                        let p = CGPoint(x: x(last.time), y: y(last.mmol))
                        let color = ink(last.mmol)
                        dot(in: &context, at: p, radius: 10, color: color.opacity(0.16))
                        dot(in: &context, at: p, radius: 6, color: Paint.paper)
                        dot(in: &context, at: p, radius: 4.3, color: color)
                    }
                    for point in window.samples where window.conflicts.contains(point.time) {
                        let location = CGPoint(x: x(point.time), y: y(point.mmol))
                        dot(in: &context, at: location, radius: 4.5, color: Paint.orange)
                        dot(in: &context, at: location, radius: 2.5, color: Paint.paper)
                    }
                    if case .reading(let item) = selected {
                        cursor(in: &context, point: CGPoint(x: x(item.time), y: y(item.mmol)))
                    } else if let selected {
                        var rule = Path()
                        rule.move(to: CGPoint(x: x(selected.time), y: 0))
                        rule.addLine(to: CGPoint(x: x(selected.time), y: height))
                        context.stroke(rule, with: .color(Paint.dim), style: StrokeStyle(lineWidth: 1.3, dash: [4, 4]))
                    }
                }
                .frame(width: width + 20, height: height)
                .offset(x: -10)
                if selected == nil && focus == nil {
                    TraceEventLayer(events: window.events(entries, width: width, height: height), height: height)
                        .frame(width: width, height: height)
                        .allowsHitTesting(false)
                }
                let divisions = summary ? 2 : 4
                ForEach(0...divisions, id: \.self) { index in
                    let time = window.start.addingTimeInterval(window.duration * Double(index) / Double(divisions))
                    let label = time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    Text(label)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(Paint.faint)
                        .position(x: index == 0 ? leading + 16 : index == divisions && edgeInsets != nil ? width - trailing - 16
                                  : width * Double(index) / Double(divisions), y: height + 12)
                }
                if let onInspect {
                    let inspect: (CGFloat) -> Void = { point in
                        let date = window.start.addingTimeInterval(point / width * window.duration)
                        let result = window.selection(near: date)
                        if selected != result { onInspect(result) }
                    }
                    Rectangle().fill(.clear).contentShape(.rect).frame(width: width, height: height)
                        .gesture(DragGesture(minimumDistance: 6).onChanged { inspect($0.location.x) })
                        .simultaneousGesture(SpatialTapGesture().onEnded { inspect($0.location.x) })
                }
            }
        }
        .frame(height: height + 23)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Glucose history")
        .accessibilityValue(accessibleValue)
        .modifier(AdjustableTrace(window: window, selected: selected, inspect: onInspect))
    }

    private var accessibleValue: String {
        if case .reading(let item) = selected, let range {
            return "\(item.time.clock), \(item.displayValue(in: range)) millimoles per liter, \(GlucoseZone(item.mmol, range: range).title)"
        }
        return selected?.label ?? "\(window.samples.count) readings, \(window.start.clock) to \(window.end.clock), \(window.gaps.count) gaps"
    }

    private func cursor(in context: inout GraphicsContext, point: CGPoint) {
        var rule = Path()
        rule.move(to: CGPoint(x: point.x, y: 0))
        rule.addLine(to: CGPoint(x: point.x, y: height))
        context.stroke(rule, with: .color(Paint.blue.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        dot(in: &context, at: point, radius: 7, color: Paint.paper)
        dot(in: &context, at: point, radius: 5)
    }

    private func dot(in context: inout GraphicsContext, at point: CGPoint, radius: CGFloat, color: Color = Paint.blue) {
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect), with: .color(color))
    }
}

private struct AdjustableTrace: ViewModifier {
    let window: TraceWindow
    let selected: TraceSelection?
    let inspect: ((TraceSelection) -> Void)?

    @ViewBuilder func body(content: Content) -> some View {
        if let inspect {
            content.accessibilityAdjustableAction { direction in
                let anchor = selected?.time ?? window.end
                let point: Reading?
                switch direction {
                case .increment: point = window.samples.first { $0.time > anchor }
                case .decrement: point = window.samples.last { $0.time < anchor }
                @unknown default: point = nil
                }
                if let point { inspect(window.selection(near: point.time)) }
            }
        } else { content }
    }
}

extension Path {
    /// Interpolating cubic with a slope cap. A peak stays at the recorded value.
    static func glucoseCurve(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        func slope(_ i: Int) -> CGFloat {
            guard i > 0, i < points.count - 1 else { return 0 }
            let p = points[i - 1], q = points[i], r = points[i + 1]
            let a = (q.y - p.y) / max(0.01, q.x - p.x)
            let b = (r.y - q.y) / max(0.01, r.x - q.x)
            return a * b <= 0 ? 0 : (2 * a * b) / (a + b)
        }
        for i in 1..<points.count {
            let a = points[i - 1], b = points[i]
            let distance = (b.x - a.x) / 3
            path.addCurve(to: b, control1: CGPoint(x: a.x + distance, y: a.y + distance * slope(i - 1)),
                          control2: CGPoint(x: b.x - distance, y: b.y - distance * slope(i)))
        }
        return path
    }
}
