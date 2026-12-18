import Foundation
import HealthKit
import SwiftData

extension HealthKeys {
    static let readWeight = "health.readWeight"
    static let writeWeight = "health.writeWeight"
    /// Health samples the person deleted in Leo, so they aren't imported again.
    static let skippedWeights = "health.skippedWeights"
}

/// Weigh-ins to and from Apple Health. Samples Leo writes carry the weigh-in's id.
@MainActor
enum HealthWeights {
    private static let store = HealthService.store
    private static let bodyMass = HKQuantityType(.bodyMass)
    private static var defaults: UserDefaults { .standard }

    static var reads: Bool { HealthService.isAvailable && defaults.bool(forKey: HealthKeys.readWeight) }
    static var writes: Bool { HealthService.isAvailable && defaults.bool(forKey: HealthKeys.writeWeight) }

    static func requestAccess(read: Bool, write: Bool) async {
        guard HealthService.isAvailable else { return }
        try? await store.requestAuthorization(toShare: write ? [bodyMass] : [], read: read ? [bodyMass] : [])
    }

    /// Adds weigh-ins from Health that Leo doesn't have yet. Returns how many were added.
    @discardableResult
    static func importNew(into context: ModelContext) async -> Int {
        guard reads else { return 0 }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: bodyMass)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: 2000
        )
        guard let samples = try? await descriptor.result(for: store) else { return 0 }
        let existing = (try? context.fetch(FetchDescriptor<WeightEntry>())) ?? []
        var known = Set(existing.map(\.healthID).filter { !$0.isEmpty })
        known.formUnion(existing.map(\.id.uuidString))
        known.formUnion(defaults.stringArray(forKey: HealthKeys.skippedWeights) ?? [])
        var added = 0
        for sample in samples {
            // Leo's own samples carry the weigh-in id.
            if let ours = sample.metadata?[HKMetadataKeyExternalUUID] as? String, known.contains(ours) { continue }
            let id = sample.uuid.uuidString
            guard !known.contains(id) else { continue }
            let kg = sample.quantity.doubleValue(for: .gramUnit(with: .kilo))
            guard kg > 20, kg < 400 else { continue }
            context.insert(WeightEntry(date: sample.startDate, kilograms: (kg * 10).rounded() / 10, source: "health", healthID: id))
            known.insert(id)
            added += 1
        }
        if added > 0 { try? context.save() }
        return added
    }

    /// Writes or rewrites a weigh-in logged in Leo.
    static func save(_ entry: WeightEntry) async {
        guard writes, !entry.isFromHealth else { return }
        let id = entry.id.uuidString
        await remove(id: id)
        let sample = HKQuantitySample(
            type: bodyMass,
            quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: entry.kilograms),
            start: entry.date,
            end: entry.date,
            metadata: [HKMetadataKeyExternalUUID: id]
        )
        do {
            try await store.save(sample)
        } catch {
            healthLog.error("Saving weight to Health failed: \(error.localizedDescription)")
        }
    }

    /// Removes a weigh-in's sample from Health (Leo's own), or remembers not to import it again.
    static func delete(_ entry: WeightEntry) {
        // Read everything now: the entry is deleted right after.
        let isFromHealth = entry.isFromHealth, healthID = entry.healthID, id = entry.id.uuidString
        if isFromHealth {
            var skipped = defaults.stringArray(forKey: HealthKeys.skippedWeights) ?? []
            skipped.append(healthID)
            defaults.set(skipped, forKey: HealthKeys.skippedWeights)
        } else if writes {
            Task { await remove(id: id) }
        }
    }

    private static func remove(id: String) async {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [id])
        _ = try? await store.deleteObjects(of: bodyMass, predicate: predicate)
    }
}
