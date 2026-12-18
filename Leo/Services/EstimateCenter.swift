import Foundation
import SwiftData
import Observation

/// Runs AI estimates for journal lines in the background and tracks their progress,
/// so the page can show "Searching", "Reading", "Calculating" next to each line.
@Observable
final class EstimateCenter {
    /// Lines being estimated, with the latest stage (nil until the server reports one).
    private(set) var running: [UUID: EstimateStage?] = [:]
    /// Lines whose last estimate failed, with the reason.
    private(set) var failures: [UUID: String] = [:]

    /// The shortest time a progress word stays on screen.
    static let minimumWordTime: Duration = .seconds(1)

    func isRunning(_ meal: Meal) -> Bool { running.keys.contains(meal.id) }
    func stage(for meal: Meal) -> EstimateStage? { running[meal.id] ?? nil }
    func failure(for meal: Meal) -> String? { failures[meal.id] }

    /// Pass `previous` after the user edits a line's text: the estimate then starts from the old
    /// numbers and replaces every item, including ones added by hand or by barcode.
    func estimate(_ meal: Meal, in context: ModelContext, previous: NutritionEstimator.Previous? = nil) {
        guard !isRunning(meal), !meal.note.isEmpty || meal.photo != nil else { return }
        let id = meal.id
        let bias = EstimateBias(rawValue: UserDefaults.standard.string(forKey: AIKeys.bias) ?? "") ?? .balanced
        running[id] = .some(nil)
        failures[id] = nil
        // Each word ("Thinking", "Searching", "Reading", "Calculating") stays up for at least
        // `minimumWordTime`, so quick answers don't flash past. Stages from the server queue up here.
        let (stages, feed) = AsyncStream.makeStream(of: EstimateStage.self)
        let clock = ContinuousClock()
        var shownAt = clock.now
        let pacer = Task { @MainActor in
            for await stage in stages {
                try? await clock.sleep(until: shownAt + Self.minimumWordTime)
                running[id] = stage
                shownAt = clock.now
            }
            try? await clock.sleep(until: shownAt + Self.minimumWordTime)
        }
        Task {
            defer { running[id] = nil }
            do {
                let result: NutritionEstimator.Result
                do {
                    result = try await NutritionEstimator.estimate(text: meal.note, photo: meal.photo, bias: bias, previous: previous) { stage in
                        feed.yield(stage)
                    }
                    feed.finish()
                    await pacer.value
                } catch {
                    feed.finish()
                    await pacer.value
                    throw error
                }
                if previous != nil {
                    meal.items = result.items
                    meal.title = result.title
                } else {
                    meal.items = meal.items.filter { $0.source != .ai } + result.items
                    if meal.title.isEmpty { meal.title = result.title }
                }
                meal.tidyNote = result.tidy
                meal.estimateDescription = result.description
                meal.estimateReasoning = result.reasoning
                meal.estimateConfidence = result.confidence
                meal.sources = result.sources
                try? context.save()
            } catch {
                failures[id] = error.localizedDescription
            }
        }
    }
}
