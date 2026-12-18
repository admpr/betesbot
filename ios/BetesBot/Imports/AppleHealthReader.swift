import CryptoKit
import Foundation
import HealthKit

struct HealthWorkout: Sendable {
    let id: String
    let start: Date
    let end: Date
    let name: String
    let source: String
    var reference: HealthReference?
}

struct HealthCarbs: Sendable {
    let id: String
    let time: Date
    let grams: Double
    let source: String
    let isDailyTotal: Bool
    var reference: HealthReference?
}

struct HealthImport: Sendable {
    let workouts: [HealthWorkout]
    let carbs: [HealthCarbs]
}

struct AppleHealthReader: HealthSource {
    enum Failure: LocalizedError {
        case unavailable
        case invalidInterval

        var errorDescription: String? {
            switch self {
            case .unavailable: "Apple Health is unavailable on this device."
            case .invalidInterval: "Choose an end date after the start date."
            }
        }
    }

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    var available: Bool { Self.isAvailable }

    /// Reads samples starting in [from, to), preserving their original boundaries.
    /// HealthKit deliberately makes denied read access indistinguishable from no data.
    static func read(from: Date, to: Date) async throws -> HealthImport {
        guard from < to else { throw Failure.invalidInterval }
        return try await Self().changes(since: HealthCursor(start: from), until: to, authorize: true).records
    }

    // Use one anchor per type, and keep the lower bound fixed across launches.
    // Only the explicit preview requests access. Foreground checks never prompt.
    func changes(since cursor: HealthCursor, until end: Date, authorize: Bool) async throws -> HealthChanges {
        guard cursor.start < end else { throw Failure.invalidInterval }
        guard available else { throw Failure.unavailable }

        let store = HKHealthStore()
        let carbs = HKQuantityType(.dietaryCarbohydrates)
        try Task.checkCancellation()
        if authorize {
            try await store.requestAuthorization(toShare: [], read: [HKObjectType.workoutType(), carbs])
        }
        let interval = HKQuery.predicateForSamples(withStart: cursor.start, end: nil, options: .strictStartDate)
        let workoutQuery = HKAnchoredObjectQueryDescriptor(
            predicates: [.workout(interval)], anchor: try Self.restore(cursor.workouts))
        let foodQuery = HKAnchoredObjectQueryDescriptor(
            predicates: [.quantitySample(type: carbs, predicate: interval)], anchor: try Self.restore(cursor.carbs))
        try Task.checkCancellation()
        let workouts = try await workoutQuery.result(for: store)
        try Task.checkCancellation()
        let samples = try await foodQuery.result(for: store)
        try Task.checkCancellation()
        var next = cursor
        // A pre-logged entry must still be discoverable once its time arrives.
        if workouts.addedSamples.allSatisfy({ $0.startDate < end }) {
            next.workouts = try NSKeyedArchiver.archivedData(withRootObject: workouts.newAnchor, requiringSecureCoding: true)
        }
        if samples.addedSamples.allSatisfy({ $0.startDate < end }) {
            next.carbs = try NSKeyedArchiver.archivedData(withRootObject: samples.newAnchor, requiringSecureCoding: true)
        }
        let records = HealthImport(
            workouts: workouts.addedSamples.filter { $0.startDate < end }
                .map(Self.workoutEntry).sorted { $0.start < $1.start },
            carbs: samples.addedSamples.filter { $0.startDate < end }
                .compactMap { Self.carbohydrateEntry($0, source: $0.sourceRevision.source.name) }
                .sorted { $0.time < $1.time }
        )
        let removed = workouts.deletedObjects.map { "health-workout-\($0.uuid.uuidString)" }
            + samples.deletedObjects.map { "health-carbs-\($0.uuid.uuidString)" }
        return HealthChanges(records: records, deleted: Set(removed), next: next)
    }

    private static func restore(_ data: Data?) throws -> HKQueryAnchor? {
        guard let data else { return nil }
        return try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
    }

    private static func reference(_ sample: HKSample, id: String) -> HealthReference? {
        guard let sync = sample.metadata?[HKMetadataKeySyncIdentifier] as? String, !sync.isEmpty else { return nil }
        let key = [sample.sampleType.identifier, sample.sourceRevision.source.bundleIdentifier, sync].joined(separator: "\u{0}")
        return HealthReference(sampleID: id, identity: Data(SHA256.hash(data: Data(key.utf8))))
    }

    static func workoutEntry(_ workout: HKWorkout) -> HealthWorkout {
        let id = "health-workout-\(workout.uuid.uuidString)"
        return HealthWorkout(id: id, start: workout.startDate, end: workout.endDate,
                             name: activityName(workout.workoutActivityType), source: workout.sourceRevision.source.name,
                             reference: reference(workout, id: id))
    }

    static func carbohydrateEntry(
        _ sample: HKQuantitySample, source: String, calendar: Calendar = .current
    ) -> HealthCarbs? {
        let grams = sample.quantity.doubleValue(for: .gram())
        guard grams.isFinite, grams > 0 else { return nil }

        // A midnight timestamp alone says nothing about a meal or a daily total.
        // Match a whole civil day, including 23/25-hour days and inclusive 23:59:59 ends.
        var local = calendar
        if let identifier = sample.metadata?[HKMetadataKeyTimeZone] as? String,
           let zone = TimeZone(identifier: identifier) {
            local.timeZone = zone
        }
        let day = local.dateInterval(of: .day, for: sample.startDate)
        let daily = day.map {
            sample.startDate == $0.start && (0...1).contains($0.end.timeIntervalSince(sample.endDate))
        } ?? false

        let id = "health-carbs-\(sample.uuid.uuidString)"
        return HealthCarbs(
            id: id,
            time: sample.startDate,
            grams: grams,
            source: source,
            isDailyTotal: daily,
            reference: reference(sample, id: id)
        )
    }

    static func activityName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: "Running"
        case .walking: "Walking"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .hiking: "Hiking"
        case .rowing: "Rowing"
        case .elliptical: "Elliptical"
        case .stairClimbing, .stairs: "Stairs"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength training"
        case .highIntensityIntervalTraining: "HIIT"
        case .coreTraining: "Core training"
        case .mixedCardio: "Mixed cardio"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .dance, .cardioDance, .socialDance: "Dance"
        case .soccer: "Football"
        case .tennis: "Tennis"
        case .basketball: "Basketball"
        case .downhillSkiing, .crossCountrySkiing: "Skiing"
        case .snowboarding: "Snowboarding"
        default: "Workout"
        }
    }
}
