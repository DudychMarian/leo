import Foundation
import SwiftData
import CryptoKit
import os

private let syncLog = Logger(subsystem: "com.example.leo", category: "sync")

/// Keeps the journal, weigh-ins, saved meals and settings in step with Leo's server.
///
/// The phone stays the source of truth while you use it: everything is saved locally first,
/// then sent in the background. For each record the engine remembers a fingerprint of what it
/// last sent or received, so it only sends what changed, and a record that disappeared locally
/// is sent as deleted. The server answers with everything newer than the last change number seen.
@Observable
@MainActor
final class SyncEngine {
    static let shared = SyncEngine()

    private(set) var isSyncing = false
    private(set) var lastSynced: Date?
    private(set) var lastError: String?

    var container: ModelContainer?
    private var state = State.load()
    private var pending: Task<Void, Never>?
    private var again = false

    // MARK: Triggers

    /// Coalesces bursts of changes (typing, estimates finishing) into one sync a few seconds later.
    func requestSync(pull: Bool = false, delay: Duration = .seconds(3)) {
        guard Session.token != nil else { return }
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await sync(pull: pull)
        }
    }

    /// Sends local changes; with `pull`, also asks the server even when nothing changed here.
    func sync(pull: Bool = true) async {
        guard Session.token != nil, let context = container?.mainContext else { return }
        guard !isSyncing else {
            again = true
            return
        }
        isSyncing = true
        defer {
            isSyncing = false
            if again {
                again = false
                requestSync(pull: true, delay: .milliseconds(300))
            }
        }
        do {
            var more = true
            var first = true
            while more {
                more = try await round(context: context, pull: pull || !first)
                first = false
            }
            try await syncPhotos(context: context)
            lastSynced = .now
            lastError = nil
        } catch let failure as LeoAPI.Failure where failure.isSignedOut {
            lastError = failure.message
            AccountStore.shared.sessionExpired()
        } catch {
            lastError = error.localizedDescription
            syncLog.error("Sync failed: \(error.localizedDescription)")
        }
    }

    // MARK: One round trip

    /// Returns true when the server has more to send.
    private func round(context: ModelContext, pull: Bool) async throws -> Bool {
        let meals = try context.fetch(FetchDescriptor<Meal>())
        let weights = try context.fetch(FetchDescriptor<WeightEntry>())
        let saved = try context.fetch(FetchDescriptor<SavedMeal>())

        var request = Request(since: state.cursor)
        var sentEntries: [String: String] = [:]
        var sentWeights: [String: String] = [:]
        var sentSaved: [String: String] = [:]

        for meal in meals {
            let dto = EntryDTO(meal)
            let print = fingerprint(dto)
            if state.entries[dto.id] != print {
                request.entries.append(dto)
                sentEntries[dto.id] = print
            }
        }
        for id in Set(state.entries.keys).subtracting(meals.map { $0.id.key }) {
            request.entries.append(.deleted(id))
            sentEntries[id] = nil
        }
        for weight in weights {
            let dto = WeighInDTO(weight)
            let print = fingerprint(dto)
            if state.weighIns[dto.id] != print {
                request.weighIns.append(dto)
                sentWeights[dto.id] = print
            }
        }
        for id in Set(state.weighIns.keys).subtracting(weights.map { $0.id.key }) {
            request.weighIns.append(.deleted(id))
        }
        for meal in saved {
            let dto = SavedMealDTO(meal)
            let print = fingerprint(dto)
            if state.savedMeals[dto.id] != print {
                request.savedMeals.append(dto)
                sentSaved[dto.id] = print
            }
        }
        for id in Set(state.savedMeals.keys).subtracting(saved.map { $0.id.key }) {
            request.savedMeals.append(.deleted(id))
        }
        let settings = SyncedSettings.current()
        let settingsPrint = fingerprint(settings)
        if state.settings != settingsPrint { request.settings = settings }

        let hasChanges = !request.entries.isEmpty || !request.weighIns.isEmpty
            || !request.savedMeals.isEmpty || request.settings != nil
        guard hasChanges || pull else { return false }

        let data = try await LeoAPI.send("sync", method: "POST", json: request, timeout: 60)
        let response = try LeoAPI.decoder.decode(Response.self, from: data)

        // What we sent is now on the server.
        for dto in request.entries { state.entries[dto.id] = dto.deleted ? nil : sentEntries[dto.id] }
        for dto in request.weighIns { state.weighIns[dto.id] = dto.deleted ? nil : sentWeights[dto.id] }
        for dto in request.savedMeals { state.savedMeals[dto.id] = dto.deleted ? nil : sentSaved[dto.id] }
        if request.settings != nil { state.settings = settingsPrint }

        try apply(response, context: context, meals: meals, weights: weights, saved: saved)
        state.cursor = response.cursor
        state.save()
        return response.hasMore
    }

    /// Writes what came from the server into the local store.
    private func apply(_ response: Response, context: ModelContext, meals: [Meal], weights: [WeightEntry], saved: [SavedMeal]) throws {
        var mealsByID = Dictionary(meals.map { ($0.id.key, $0) }, uniquingKeysWith: { a, _ in a })
        for dto in response.entries {
            if dto.deleted {
                if let meal = mealsByID[dto.id] { context.delete(meal) }
                mealsByID[dto.id] = nil
                state.entries[dto.id] = nil
                state.photos[dto.id] = nil
                continue
            }
            guard let uuid = UUID(uuidString: dto.id) else { continue }
            let meal = mealsByID[dto.id] ?? {
                let meal = Meal(kind: MealKind(rawValue: dto.kind) ?? .snack)
                meal.id = uuid
                context.insert(meal)
                mealsByID[dto.id] = meal
                return meal
            }()
            dto.apply(to: meal)
            if !dto.hasPhoto, meal.photo != nil {
                meal.photo = nil
                meal.thumbnail = nil
                state.photos[dto.id] = nil
            }
            state.entries[dto.id] = fingerprint(EntryDTO(meal))
        }

        var weightsByID = Dictionary(weights.map { ($0.id.key, $0) }, uniquingKeysWith: { a, _ in a })
        for dto in response.weighIns {
            if dto.deleted {
                if let weight = weightsByID[dto.id] { context.delete(weight) }
                weightsByID[dto.id] = nil
                state.weighIns[dto.id] = nil
                continue
            }
            guard let uuid = UUID(uuidString: dto.id) else { continue }
            let weight = weightsByID[dto.id] ?? {
                let weight = WeightEntry(kilograms: dto.kilograms)
                weight.id = uuid
                context.insert(weight)
                weightsByID[dto.id] = weight
                return weight
            }()
            weight.date = dto.measuredAt
            weight.kilograms = dto.kilograms
            weight.note = dto.note
            weight.source = dto.source
            weight.healthID = dto.healthID
            state.weighIns[dto.id] = fingerprint(WeighInDTO(weight))
        }

        var savedByID = Dictionary(saved.map { ($0.id.key, $0) }, uniquingKeysWith: { a, _ in a })
        for dto in response.savedMeals {
            if dto.deleted {
                if let meal = savedByID[dto.id] { context.delete(meal) }
                savedByID[dto.id] = nil
                state.savedMeals[dto.id] = nil
                continue
            }
            guard let uuid = UUID(uuidString: dto.id) else { continue }
            let meal = savedByID[dto.id] ?? {
                let meal = SavedMeal(name: dto.name, kind: MealKind(rawValue: dto.kind) ?? .snack, items: dto.items)
                meal.id = uuid
                context.insert(meal)
                savedByID[dto.id] = meal
                return meal
            }()
            meal.name = dto.name
            meal.kindRaw = dto.kind
            meal.items = dto.items
            meal.lastUsed = dto.lastUsed
            meal.useCount = dto.useCount
            state.savedMeals[dto.id] = fingerprint(SavedMealDTO(meal))
        }

        if let settings = response.settings {
            settings.apply()
            state.settings = fingerprint(SyncedSettings.current())
        }
        try context.save()
    }

    // MARK: Photos

    private func syncPhotos(context: ModelContext) async throws {
        let meals = try context.fetch(FetchDescriptor<Meal>())
        for meal in meals {
            let key = meal.id.key
            // Only once the entry itself is on the server.
            guard state.entries[key] != nil else { continue }
            if let photo = meal.photo {
                let print = photoFingerprint(photo)
                guard state.photos[key] != print else { continue }
                _ = try await LeoAPI.send("photos/\(key)", method: "PUT", body: photo, contentType: "image/jpeg", timeout: 60)
                state.photos[key] = print
                state.save()
            } else if state.photos[key] == nil, state.remotePhotos.contains(key) {
                let data = try await LeoAPI.send("photos/\(key)", timeout: 60)
                if let prepared = ImageProcessing.prepare(data) {
                    meal.photo = data
                    meal.thumbnail = prepared.thumbnail
                    state.photos[key] = photoFingerprint(data)
                }
                state.remotePhotos.remove(key)
                state.save()
            }
        }
        try context.save()
    }

    // MARK: Local data

    /// Removes everything this account stored on the phone (on sign-out or account deletion).
    func wipeLocal() {
        pending?.cancel()
        if let context = container?.mainContext {
            try? context.delete(model: Meal.self)
            try? context.delete(model: WeightEntry.self)
            try? context.delete(model: SavedMeal.self)
            try? context.delete(model: CustomFood.self)
            try? context.save()
        }
        SyncedSettings.reset()
        state = State()
        state.save()
        lastSynced = nil
        lastError = nil
    }

    /// True when the phone has journal data that was never sent to any account.
    var hasLocalData: Bool {
        guard let context = container?.mainContext else { return false }
        return ((try? context.fetchCount(FetchDescriptor<Meal>())) ?? 0) > 0
            || ((try? context.fetchCount(FetchDescriptor<WeightEntry>())) ?? 0) > 0
    }

    // MARK: Fingerprints

    private func fingerprint(_ value: some Encodable) -> String {
        let data = (try? LeoAPI.encoder.encode(value)) ?? Data()
        return SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    private func photoFingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    fileprivate func noteRemotePhoto(_ id: String) { state.remotePhotos.insert(id) }
}

// MARK: - Saved sync state

extension SyncEngine {
    struct State: Codable {
        var cursor = 0
        var entries: [String: String] = [:]
        var weighIns: [String: String] = [:]
        var savedMeals: [String: String] = [:]
        var photos: [String: String] = [:]
        /// Entries the server has a photo for that this phone hasn't downloaded yet.
        var remotePhotos: Set<String> = []
        var settings: String?

        private static var url: URL {
            URL.applicationSupportDirectory.appending(path: "sync-state.json")
        }

        static func load() -> State {
            guard let data = try? Data(contentsOf: url) else { return State() }
            return (try? JSONDecoder().decode(State.self, from: data)) ?? State()
        }

        func save() {
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(self).write(to: Self.url, options: .atomic)
        }
    }
}

// MARK: - Wire format

private extension UUID {
    /// Postgres writes UUIDs in lower case.
    var key: String { uuidString.lowercased() }
}

private struct Request: Encodable {
    var since: Int
    var entries: [EntryDTO] = []
    var weighIns: [WeighInDTO] = []
    var savedMeals: [SavedMealDTO] = []
    var settings: SyncedSettings?
}

private struct Response: Decodable {
    let cursor: Int
    let hasMore: Bool
    let entries: [EntryDTO]
    let weighIns: [WeighInDTO]
    let savedMeals: [SavedMealDTO]
    let settings: SyncedSettings?
}

private struct EntryDTO: Codable {
    var id: String
    var eatenAt: Date
    var kind: String
    var note: String
    var title: String
    /// Optional so entries from a server without the field still decode.
    var tidy: String?
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var items: [FoodItem]
    var description: String
    var reasoning: String
    var confidence: Int
    var sources: [EstimateSource]
    var hasPhoto: Bool
    var deleted: Bool

    init(_ meal: Meal) {
        let total = meal.nutrition
        id = meal.id.key
        eatenAt = meal.date
        kind = meal.kindRaw
        note = meal.note
        title = meal.title
        tidy = meal.tidyNote
        calories = total.calories
        protein = total.protein
        carbs = total.carbs
        fat = total.fat
        items = meal.items
        description = meal.estimateDescription
        reasoning = meal.estimateReasoning
        confidence = min(max(meal.estimateConfidence, 0), 100)
        sources = meal.sources
        hasPhoto = meal.photo != nil
        deleted = false
    }

    static func deleted(_ id: String) -> EntryDTO {
        var dto = EntryDTO(Meal(kind: .snack))
        dto.id = id
        dto.deleted = true
        return dto
    }

    @MainActor
    func apply(to meal: Meal) {
        meal.date = eatenAt
        meal.kindRaw = kind
        meal.note = note
        meal.title = title
        meal.tidyNote = tidy ?? ""
        meal.items = items
        meal.estimateDescription = description
        meal.estimateReasoning = reasoning
        meal.estimateConfidence = confidence
        meal.sources = sources
        if hasPhoto, meal.photo == nil { SyncEngine.shared.noteRemotePhoto(id) }
    }
}

private struct WeighInDTO: Codable {
    var id: String
    var measuredAt: Date
    var kilograms: Double
    var note: String
    var source: String
    var healthID: String
    var deleted: Bool

    init(_ weight: WeightEntry) {
        id = weight.id.key
        measuredAt = weight.date
        kilograms = weight.kilograms
        note = weight.note
        source = weight.source
        healthID = weight.healthID
        deleted = false
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        measuredAt = try c.decode(Date.self, forKey: .measuredAt)
        kilograms = try c.decode(Double.self, forKey: .kilograms)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? ""
        healthID = try c.decodeIfPresent(String.self, forKey: .healthID) ?? ""
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
    }

    static func deleted(_ id: String) -> WeighInDTO {
        var dto = WeighInDTO(WeightEntry(kilograms: 0))
        dto.id = id
        dto.deleted = true
        return dto
    }
}

private struct SavedMealDTO: Codable {
    var id: String
    var name: String
    var kind: String
    var items: [FoodItem]
    var lastUsed: Date
    var useCount: Int
    var deleted: Bool

    init(_ meal: SavedMeal) {
        id = meal.id.key
        name = meal.name
        kind = meal.kindRaw
        items = meal.items
        lastUsed = meal.lastUsed
        useCount = meal.useCount
        deleted = false
    }

    static func deleted(_ id: String) -> SavedMealDTO {
        var dto = SavedMealDTO(SavedMeal(name: "", kind: .snack, items: []))
        dto.id = id
        dto.deleted = true
        return dto
    }
}

// MARK: - Settings

/// Goals, health profile and preferences that follow the account. Device settings
/// (appearance, dictation language, Apple Health, reminders, location) stay on each phone.
struct SyncedSettings: Codable {
    enum Value: Codable, Equatable {
        case bool(Bool), number(Double), text(String)

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(Bool.self) { self = .bool(value) }
            else if let value = try? container.decode(Double.self) { self = .number(value) }
            else { self = .text(try container.decode(String.self)) }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .bool(let value): try container.encode(value)
            case .number(let value): try container.encode(value)
            case .text(let value): try container.encode(value)
            }
        }
    }

    private enum Kind { case bool, double, int, text }

    private static let keys: [(String, Kind)] = [
        (ProfileKeys.name, .text), (ProfileKeys.sex, .text), (ProfileKeys.birthYear, .int), (ProfileKeys.birthday, .double),
        (ProfileKeys.heightCm, .double), (ProfileKeys.activity, .text),
        (ProfileKeys.targetWeight, .double), (ProfileKeys.targetDate, .double), (ProfileKeys.direction, .text),
        (GoalKeys.fiber, .double), (GoalKeys.sugar, .double), (GoalKeys.sodium, .double), (GoalKeys.water, .double),
        (GoalKeys.calories, .double), (GoalKeys.protein, .double), (GoalKeys.carbs, .double), (GoalKeys.fat, .double),
        (AIKeys.consent, .bool), (AIKeys.asked, .bool), (AIKeys.autoEstimate, .bool), (AIKeys.bias, .text),
        (PreferenceKeys.summarizeText, .bool), (PreferenceKeys.suggestFoods, .bool),
        (PreferenceKeys.barCalories, .bool), (PreferenceKeys.barCarbs, .bool),
        (PreferenceKeys.barProtein, .bool), (PreferenceKeys.barFat, .bool),
    ]

    var values: [String: Value]

    init(values: [String: Value]) { self.values = values }
    init(from decoder: Decoder) throws { values = try [String: Value](from: decoder) }
    func encode(to encoder: Encoder) throws { try values.encode(to: encoder) }

    static func current() -> SyncedSettings {
        let defaults = UserDefaults.standard
        var values: [String: Value] = [:]
        for (key, kind) in keys where defaults.object(forKey: key) != nil {
            switch kind {
            case .bool: values[key] = .bool(defaults.bool(forKey: key))
            case .double: values[key] = .number(defaults.double(forKey: key))
            case .int: values[key] = .number(Double(defaults.integer(forKey: key)))
            case .text: values[key] = defaults.string(forKey: key).map(Value.text)
            }
        }
        return SyncedSettings(values: values)
    }

    func apply() {
        let defaults = UserDefaults.standard
        for (key, kind) in Self.keys {
            guard let value = values[key] else { continue }
            switch (kind, value) {
            case (.bool, .bool(let flag)): if defaults.object(forKey: key) as? Bool != flag { defaults.set(flag, forKey: key) }
            case (.double, .number(let number)): if defaults.object(forKey: key) as? Double != number { defaults.set(number, forKey: key) }
            case (.int, .number(let number)): if defaults.object(forKey: key) as? Int != Int(number) { defaults.set(Int(number), forKey: key) }
            case (.text, .text(let text)): if defaults.string(forKey: key) != text { defaults.set(text, forKey: key) }
            default: break
            }
        }
    }

    static func reset() {
        for (key, _) in keys { UserDefaults.standard.removeObject(forKey: key) }
    }
}
