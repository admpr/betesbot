import Foundation

/// Imports and the demo builder keep sensor history in ascending timestamp order.
/// Only collect manual readings once per review, even when comparing many mornings.
struct GlucoseHistory {
    let sensor: [Reading]
    let manual: [Reading]

    init(diary: Diary) {
        sensor = diary.sensor
        manual = diary.entries.compactMap { entry -> Reading? in
            guard case .glucose(let value) = entry.details else { return nil }
            return Reading(id: entry.id, time: entry.time, mmol: value, source: entry.source)
        }.sorted(by: Reading.ordered)
    }

    var latest: Reading? {
        guard let last = sensor.last else { return manual.last }
        guard let other = manual.last else { return last }
        return Reading.ordered(last, other) ? other : last
    }

    var all: [Reading] {
        manual.isEmpty ? sensor : (sensor + manual).sorted(by: Reading.ordered)
    }

    func on(_ day: Date, calendar: Calendar = .current) -> [Reading] {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return [] }
        let trace = sensor.within(interval)
        let added = manual.within(interval)
        guard !added.isEmpty else { return Array(trace) }
        return (trace + added).sorted(by: Reading.ordered)
    }
}

private extension Array where Element == Reading {
    /// Half-open local calendar days include both hours when clocks fall back.
    func within(_ interval: DateInterval) -> ArraySlice<Reading> {
        func firstIndex(atOrAfter time: Date) -> Int {
            var low = startIndex
            var high = endIndex
            while low < high {
                let mid = low + (high - low) / 2
                if self[mid].time < time { low = mid + 1 } else { high = mid }
            }
            return low
        }
        return self[firstIndex(atOrAfter: interval.start)..<firstIndex(atOrAfter: interval.end)]
    }
}
