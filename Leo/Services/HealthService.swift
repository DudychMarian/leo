import Foundation
import HealthKit
import os

let healthLog = Logger(subsystem: "com.example.leo", category: "health")

enum HealthKeys {
    static let enabled = "health.enabled"
    /// Meal id → signature of what was last written, so only changed entries are rewritten.
    static let synced = "health.synced"
}

/// Writes journal entries to Apple Health and reads activity back.
/// Each entry's samples carry the entry's id, so editing or deleting an entry replaces or removes them.
enum HealthService {
    static let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static var defaults: UserDefaults { .standard }

    static var isEnabled: Bool { isAvailable && defaults.bool(forKey: HealthKeys.enabled) }

    private static let energy = HKQuantityType(.dietaryEnergyConsumed)
    private static let protein = HKQuantityType(.dietaryProtein)
    private static let carbs = HKQuantityType(.dietaryCarbohydrates)
    private static let fat = HKQuantityType(.dietaryFatTotal)
    private static let active = HKQuantityType(.activeEnergyBurned)
    private static let resting = HKQuantityType(.basalEnergyBurned)
    private static let steps = HKQuantityType(.stepCount)

    private static var writeTypes: Set<HKSampleType> { [energy, protein, carbs, fat] }
    private static var readTypes: Set<HKObjectType> { [active, resting, steps, HKWorkoutType.workoutType()] }

    /// Shows the Health permission sheet for anything not asked about yet.
    static func requestAccess() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
    }

    // MARK: Writing

    struct Entry: Sendable {
        let id: UUID
        let date: Date
        let name: String
        let nutrition: Nutrition
    }

    /// Brings Apple Health in line with the journal: writes new or changed entries and removes deleted ones.
    static func sync(_ entries: [Entry]) async {
        guard isEnabled else { return }
        let sendCalories = true
        let sendMacros = true
        var synced = defaults.dictionary(forKey: HealthKeys.synced) as? [String: String] ?? [:]

        var wanted: [String: (Entry, String)] = [:]
        for entry in entries {
            let n = entry.nutrition
            let signature = [entry.date.timeIntervalSince1970, n.calories, n.protein, n.carbs, n.fat]
                .map { String(format: "%.1f", $0) }.joined(separator: "|") + "|\(sendCalories)\(sendMacros)|\(entry.name)"
            wanted[entry.id.uuidString] = (entry, signature)
        }

        let stale = Set(synced.keys).subtracting(wanted.keys)
        let changed = wanted.filter { synced[$0.key] != $0.value.1 }
        guard !stale.isEmpty || !changed.isEmpty else { return }

        // Changed entries are cleared first even if this phone never wrote them, so data that
        // came back through sync (a new phone, signing in again) isn't written to Health twice.
        let toRemove = Array(stale) + Array(changed.keys)
        if !toRemove.isEmpty {
            let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: toRemove)
            for type in writeTypes {
                _ = try? await store.deleteObjects(of: type, predicate: predicate)
            }
            for id in toRemove { synced[id] = nil }
        }

        var samples: [HKQuantitySample] = []
        for (id, (entry, signature)) in changed {
            let metadata: [String: Any] = [
                HKMetadataKeyExternalUUID: id,
                HKMetadataKeyFoodType: entry.name,
            ]
            func sample(_ type: HKQuantityType, _ unit: HKUnit, _ value: Double) {
                guard value > 0 else { return }
                samples.append(HKQuantitySample(
                    type: type,
                    quantity: HKQuantity(unit: unit, doubleValue: value),
                    start: entry.date,
                    end: entry.date,
                    metadata: metadata
                ))
            }
            if sendCalories { sample(energy, .kilocalorie(), entry.nutrition.calories) }
            if sendMacros {
                sample(protein, .gram(), entry.nutrition.protein)
                sample(carbs, .gram(), entry.nutrition.carbs)
                sample(fat, .gram(), entry.nutrition.fat)
            }
            synced[id] = signature
        }
        if !samples.isEmpty {
            do {
                do {
                    try await store.save(samples)
                } catch {
                    // Right after the permission sheet closes Health can briefly refuse; try once more.
                    try await Task.sleep(for: .seconds(3))
                    try await store.save(samples)
                }
            } catch {
                healthLog.error("Saving to Health failed: \(error.localizedDescription)")
                // Not allowed or Health unavailable: forget these so the next change tries again.
                for id in changed.keys { synced[id] = nil }
            }
        }
        defaults.set(synced, forKey: HealthKeys.synced)
    }

    // MARK: Reading

    struct Activity: Equatable, Sendable {
        var burned: Double?
        var resting: Double?
        var steps: Double?
        var workouts: Int?
        var workoutMinutes: Double?

        var isEmpty: Bool { burned == nil && resting == nil && steps == nil && workouts == nil }
    }

    /// Activity for the day containing `day`, limited to what the settings allow.
    static func activity(on day: Date) async -> Activity {
        guard isEnabled else { return Activity() }
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? day
        let range = HKQuery.predicateForSamples(withStart: start, end: end)

        func sum(_ type: HKQuantityType, _ unit: HKUnit) async -> Double? {
            let descriptor = HKStatisticsQueryDescriptor(
                predicate: HKSamplePredicate.quantitySample(type: type, predicate: range),
                options: .cumulativeSum
            )
            let value = try? await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
            return value.flatMap { $0 > 0 ? $0 : nil }
        }

        var activity = Activity()
        activity.burned = await sum(active, .kilocalorie())
        activity.resting = await sum(resting, .kilocalorie())
        activity.steps = await sum(steps, .count())
        do {
            let descriptor = HKSampleQueryDescriptor(predicates: [.workout(range)], sortDescriptors: [])
            if let workouts = try? await descriptor.result(for: store), !workouts.isEmpty {
                activity.workouts = workouts.count
                activity.workoutMinutes = workouts.reduce(0) { $0 + $1.duration } / 60
            }
        }
        return activity
    }
}
