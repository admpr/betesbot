import Foundation

struct ImportBatch: Sendable {
    let source: String
    var entries: [Entry] = []
    var sensor: [Reading] = []
    var skipped = 0

    var latest: Date? { [entries.map(\.time).max(), sensor.last?.time].compactMap { $0 }.max() }

    static func libre(_ data: GlucoseImport) -> Self {
        Self(source: "LibreView", sensor: data.readings.map { Reading(id: $0.id, time: $0.time, mmol: $0.mmol) },
             skipped: data.skippedRows)
    }

    static func health(_ data: HealthImport) -> Self {
        let workouts: [Entry] = data.workouts.compactMap { sample in
            let duration = sample.end.timeIntervalSince(sample.start)
            guard duration > 0 else { return nil }
            let workout = Workout(name: sample.name, minutes: max(1, Int((duration / 60).rounded())))
            var entry = Entry(id: sample.id, source: .health(sample.source), time: sample.start, details: .workout(workout))
            entry.healthReference = sample.reference
            return entry
        }
        let nutrition = data.carbs.map { sample -> Entry in
            let meal = Meal(name: "Food entry", period: .other, carbs: sample.grams, timing: .recorded)
            var entry = Entry(id: sample.id, source: .health(sample.source), time: sample.time,
                              details: sample.isDailyTotal ? .dailyTotal(sample.grams) : .meal(meal))
            entry.healthReference = sample.reference
            return entry
        }
        return Self(source: "Apple Health", entries: workouts + nutrition,
                    skipped: data.workouts.count - workouts.count)
    }

    func newRecords(for diary: Diary) -> Self {
        var ids = Set(diary.entries.map(\.id))
        var healthIDs = Set(diary.entries.compactMap { $0.healthReference?.identity })
        var readingIDs = Set(diary.sensor.map(\.id))
        var batch = self
        batch.entries = entries.filter { entry in
            guard ids.insert(entry.id).inserted else { return false }
            if let ref = entry.healthReference { return healthIDs.insert(ref.identity).inserted }
            return true
        }
        batch.sensor = sensor.filter { readingIDs.insert($0.id).inserted }
        return batch
    }
}

extension Diary {
    @discardableResult
    mutating func apply(_ batch: ImportBatch) -> Int {
        guard demoDay == nil else { return 0 }
        let additions = batch.newRecords(for: self)
        entries.append(contentsOf: additions.entries)
        if !additions.sensor.isEmpty {
            sensor.append(contentsOf: additions.sensor)
            sensor.sort(by: Reading.ordered)
        }
        return additions.sensor.count + additions.entries.count
    }
}
