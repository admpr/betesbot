import SwiftUI

struct TraceWindow {
    let start: Date
    let end: Date
    let samples: [Reading]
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
        let selected = samples.filter { range.contains($0.time) }
        self.samples = selected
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

    func nearest(to date: Date) -> Reading? {
        samples.min { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }
    }

    var pieces: [[Reading]] {
        var segments: [[Reading]] = []
        for point in samples {
            if let last = segments.last?.last, point.time.timeIntervalSince(last.time) <= 1200 {
                segments[segments.count - 1].append(point)
            } else {
                segments.append([point])
            }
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
    var onInspect: ((Reading?) -> Void)?
    @State private var selected: Reading?

    private var markers: [Entry] {
        var dates: [Date] = []
        return entries.sorted { $0.time < $1.time }.filter { entry in
            switch entry.details {
            case .workout, .injection: break
            case .meal(let meal): if meal.timing == .unknown { return false }
            default: return false
            }
            guard (window.start...window.end).contains(entry.time), !dates.contains(where: {
                abs($0.timeIntervalSince(entry.time)) < window.duration * 0.13
            }) else { return false }
            dates.append(entry.time)
            return true
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width - 30)
            let x: (Date) -> CGFloat = { window.x($0, width: width) }
            let y: (Double) -> CGFloat = { window.y($0, height: height) }
            ZStack(alignment: .topLeading) {
                ForEach(window.ticks, id: \.self) { value in
                    Text(value.compact)
                        .font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(Paint.faint)
                        .position(x: width + 20, y: y(value))
                }
                Canvas { context, _ in
                    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
                    context.translateBy(x: 10, y: 0)
                    context.clip(to: Path(bounds.insetBy(dx: -10, dy: -7)))
                    if let focus {
                        let rect = CGRect(x: x(focus.lowerBound), y: 0,
                                          width: x(focus.upperBound) - x(focus.lowerBound), height: height)
                        context.fill(Path(roundedRect: rect, cornerRadius: 9), with: .color(Paint.blue.opacity(0.085)))
                    }
                    for value in window.ticks {
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: y(value)))
                        path.addLine(to: CGPoint(x: width, y: y(value)))
                        context.stroke(path, with: .color(Paint.line), style: StrokeStyle(lineWidth: 0.85, dash: [3, 4]))
                    }
                    for piece in window.pieces {
                        let points = piece.map { CGPoint(x: x($0.time), y: y($0.mmol)) }
                        guard let first = points.first, let last = points.last else { continue }
                        if points.count == 1 {
                            dot(in: &context, at: first, radius: 2.8)
                            continue
                        }
                        let line = curve(points)
                        var area = line
                        area.addLine(to: CGPoint(x: last.x, y: height))
                        area.addLine(to: CGPoint(x: first.x, y: height))
                        area.closeSubpath()
                        context.fill(area, with: .linearGradient(
                            Gradient(colors: [Paint.blue.opacity(0.25), Paint.blue.opacity(0.08), Paint.blue.opacity(0)]),
                            startPoint: .zero, endPoint: CGPoint(x: 0, y: height)))
                        context.stroke(line, with: .color(Paint.blue),
                                       style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    }
                    if let focus {
                        for date in [focus.lowerBound, focus.upperBound] {
                            if let nearest = window.nearest(to: date),
                               abs(nearest.time.timeIntervalSince(date)) <= 450 {
                                cursor(in: &context, point: CGPoint(x: x(nearest.time), y: y(nearest.mmol)))
                            }
                        }
                    } else if let last = window.samples.last {
                        let p = CGPoint(x: x(last.time), y: y(last.mmol))
                        dot(in: &context, at: p, radius: 10, color: Paint.blue.opacity(0.16))
                        dot(in: &context, at: p, radius: 6, color: Paint.paper)
                        dot(in: &context, at: p, radius: 4.3)
                    }
                    if let selected {
                        cursor(in: &context, point: CGPoint(x: x(selected.time), y: y(selected.mmol)))
                    }
                }
                .frame(width: width + 20, height: height)
                .offset(x: -10)
                if selected == nil && focus == nil {
                    ForEach(markers) { entry in
                        if let point = window.nearest(to: entry.time),
                           abs(point.time.timeIntervalSince(entry.time)) <= 1200 {
                            EventPin(entry: entry, y: y(point.mmol), height: height)
                                .position(x: min(width - 9, max(9, x(entry.time))), y: height / 2)
                        }
                    }
                }
                ForEach(0...4, id: \.self) { index in
                    let time = window.start.addingTimeInterval(window.duration * Double(index) / 4)
                    let label = time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    Text(label)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(Paint.faint)
                        .position(x: index == 0 ? 16 : width * Double(index) / 4, y: height + 12)
                }
                if onInspect != nil {
                    Rectangle().fill(.clear).contentShape(.rect).frame(width: width, height: height)
                        .gesture(DragGesture(minimumDistance: 6).onChanged { gesture in
                            let date = window.start.addingTimeInterval(gesture.location.x / width * window.duration)
                            let sample = window.nearest(to: date)
                            if selected?.id != sample?.id {
                                selected = sample
                                onInspect?(sample)
                            }
                        }.onEnded { _ in
                            selected = nil
                            onInspect?(nil)
                        })
                }
            }
        }
        .frame(height: height + 23)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Glucose history")
        .accessibilityValue("\(window.samples.count) readings, \(window.start.clock) to \(window.end.clock), \(window.gaps.count) gaps")
    }

    /// Interpolating cubic with a slope cap. A peak stays at the recorded value.
    private func curve(_ points: [CGPoint]) -> Path {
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

private struct EventPin: View {
    let entry: Entry
    let y: CGFloat
    let height: CGFloat

    var body: some View {
        let above = y > 45
        let offset: CGFloat = above ? -31 : 31
        ZStack {
            Rectangle().fill(entry.details.color.opacity(0.48)).frame(width: 1.4, height: 23)
                .offset(y: offset / 2)
            Circle().fill(entry.details.color).frame(width: 8, height: 8)
                .overlay(Circle().stroke(.white, lineWidth: 1.5))
            Image(systemName: entry.meal?.timing == .recorded ? "clock.badge.questionmark" : entry.details.symbol)
                .font(.system(size: 12, weight: .bold)).foregroundStyle(entry.details.color)
                .frame(width: 27, height: 27).background(entry.details.fill, in: Circle())
                .overlay(Circle().stroke(Paint.paper, lineWidth: 1.5))
                .offset(y: offset)
        }
        .offset(y: y - height / 2)
        .allowsHitTesting(false)
    }
}
