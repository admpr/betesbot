import SwiftUI

/// A meal's save time is a diary event, never a point on the glucose curve.
struct TraceEvent: Identifiable {
    enum Kind: Equatable {
        case saved
        case activity(from: CGFloat, to: CGFloat)
        case confirmed
    }

    let entry: Entry
    let kind: Kind
    let anchor: CGPoint
    let badge: CGRect
    var id: String { entry.id }
}

extension TraceWindow {
    /// Place nearby labels in different lanes without moving the underlying event in time.
    func events(_ entries: [Entry], width: CGFloat, height: CGFloat) -> [TraceEvent] {
        guard width >= 70, height >= 60 else { return [] }
        var result: [TraceEvent] = []
        let trace = samples.map { CGPoint(x: x($0.time, width: width), y: y($0.mmol, height: height)) }
        let ordered = entries.sorted { $0.time == $1.time ? $0.id < $1.id : $0.time < $1.time }
        for item in ordered {
            guard item.time <= end else { continue }
            let kind: TraceEvent.Kind
            let time: Date
            let size: CGSize
            if let finish = item.workoutEnd, finish > start, item.time < end {
                let left = max(start, item.time)
                let right = min(end, finish)
                kind = .activity(from: x(left, width: width), to: x(right, width: width))
                time = left.addingTimeInterval(right.timeIntervalSince(left) / 2)
                size = CGSize(width: 27, height: 24)
            } else {
                guard item.time >= start else { continue }
                switch item.details {
                case .meal(let meal) where meal.timing == .recorded:
                    kind = .saved
                    size = CGSize(width: 65, height: 23)
                case .meal, .injection:
                    guard item.meal?.timing != .unknown else { continue }
                    kind = .confirmed
                    size = CGSize(width: 27, height: 27)
                default: continue
                }
                time = item.time
            }
            let point = nearest(to: time)
            if kind == .confirmed && point == nil { continue }
            let anchor = CGPoint(x: x(time, width: width), y: point.map { y($0.mmol, height: height) } ?? height / 2)
            let left = max(0, min(width - size.width, anchor.x - size.width / 2))
            let half = size.height / 2
            let near = anchor.y > 45 ? -33.0 : 33.0
            let vertical: [CGFloat] = [anchor.y + near, anchor.y - near, half, height - half]
            var fallback: CGRect?
            for center in vertical where center >= half && center <= height - half {
                let badge = CGRect(origin: CGPoint(x: left, y: center - half), size: size)
                guard !result.contains(where: { $0.badge.insetBy(dx: -4, dy: -4).intersects(badge) }) else { continue }
                if fallback == nil { fallback = badge }
                let area = badge.insetBy(dx: -4, dy: -5)
                guard !trace.contains(where: { area.contains($0) }) else { continue }
                fallback = badge
                break
            }
            if let badge = fallback { result.append(TraceEvent(entry: item, kind: kind, anchor: anchor, badge: badge)) }
        }
        return result
    }
}

struct TraceEventLayer: View {
    let events: [TraceEvent]
    let height: CGFloat

    var body: some View {
        ForEach(events) { event in
            let details = event.entry.details
            let anchor = event.anchor
            let badge = event.badge
            switch event.kind {
            case .saved:
                Path { path in
                    path.move(to: CGPoint(x: anchor.x, y: badge.midY))
                    path.addLine(to: CGPoint(x: anchor.x, y: badge.midY > anchor.y ? 0 : height))
                }.stroke(Paint.orange.opacity(0.52), style: StrokeStyle(lineWidth: 1.2, dash: [2, 3]))
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                    Text("Saved")
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Paint.orange)
                .frame(width: badge.width, height: badge.height)
                .background(Paint.apricot, in: Capsule())
                .position(x: badge.midX, y: badge.midY)
            case .activity(let from, let to):
                // The bright segment spans the actual visible part of the workout.
                Capsule().fill(Paint.green.opacity(0.32))
                    .frame(width: max(1, to - from), height: 4)
                    .position(x: (from + to) / 2, y: badge.midY)
                Image(systemName: details.symbol)
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(Paint.green)
                    .frame(width: badge.width, height: badge.height)
                    .background(Paint.mint, in: Capsule())
                    .position(x: badge.midX, y: badge.midY)
            case .confirmed:
                Path { path in
                    path.move(to: anchor)
                    path.addLine(to: CGPoint(x: badge.midX, y: badge.midY))
                }.stroke(details.color.opacity(0.55), lineWidth: 1.4)
                Circle().fill(details.color).frame(width: 8, height: 8)
                    .overlay(Circle().stroke(Paint.paper, lineWidth: 1.5))
                    .position(anchor)
                Image(systemName: details.symbol)
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(details.color)
                    .frame(width: badge.width, height: badge.height)
                    .background(details.fill, in: Circle())
                    .overlay(Circle().stroke(Paint.paper, lineWidth: 1.5))
                    .position(x: badge.midX, y: badge.midY)
            }
        }
    }
}
