import Foundation
import HealthKit

struct HealthWorkout: Sendable {
    let id: String
    let start: Date
    let end: Date
    let name: String
    let source: String
}

struct HealthCarbs: Sendable {
    let id: String
    let time: Date
    let grams: Double
    let source: String
    let isDailyTotal: Bool
}

struct HealthImport: Sendable {
    let workouts: [HealthWorkout]
    let carbs: [HealthCarbs]
}

struct AppleHealthReader {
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

    /// Reads samples starting in [from, to), preserving their original boundaries.
    /// HealthKit deliberately makes denied read access indistinguishable from no data.
    static func read(from: Date, to: Date) async throws -> HealthImport {
        guard from < to else { throw Failure.invalidInterval }
        guard isAvailable else { throw Failure.unavailable }

        let store = HKHealthStore()
        let carbs = HKQuantityType(.dietaryCarbohydrates)
        try await store.requestAuthorization(toShare: [], read: [HKObjectType.workoutType(), carbs])

        let interval = HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate)
        let workoutsQuery = HKSampleQueryDescriptor(predicates: [.workout(interval)], sortDescriptors: [])
        let carbsQuery = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: carbs, predicate: interval)],
            sortDescriptors: []
        )

        try Task.checkCancellation()
        let workouts = try await workoutsQuery.result(for: store)
        try Task.checkCancellation()
        let samples = try await carbsQuery.result(for: store)
        try Task.checkCancellation()

        return HealthImport(
            workouts: workouts.map { workout in
                HealthWorkout(
                    id: "health-workout-\(workout.uuid.uuidString)",
                    start: workout.startDate,
                    end: workout.endDate,
                    name: activityName(workout.workoutActivityType),
                    source: workout.sourceRevision.source.name
                )
            }.sorted { $0.start < $1.start },
            carbs: samples.compactMap { carbohydrateEntry($0, source: $0.sourceRevision.source.name) }
                .sorted { $0.time < $1.time }
        )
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

        return HealthCarbs(
            id: "health-carbs-\(sample.uuid.uuidString)",
            time: sample.startDate,
            grams: grams,
            source: source,
            isDailyTotal: daily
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
