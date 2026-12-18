import Foundation
import SwiftData

/// Tidy Up Entries is display-only: this fills in `Meal.tidyNote` for lines that have none
/// (scanned barcodes, older entries, reused lines) with a text-only request. It never touches
/// the foods, calories or estimate, and never starts an estimate.
@MainActor
enum LineTidier {
    private struct Request: Encodable { let texts: [String]; let foods: [[String]] }
    private struct Response: Decodable { let tidy: [String] }

    /// The text a line would show untidied, or nil when there is nothing to tidy.
    static func source(of meal: Meal) -> String? {
        let text = meal.note.isEmpty ? (meal.photo == nil ? meal.title : "") : meal.note
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// For a photo line: the foods its estimate recognised in the photo, so the tidy wording
    /// names what's on the plate, not only the note.
    static func photoFoods(of meal: Meal) -> [String] {
        guard meal.photo != nil else { return [] }
        return meal.items.map(\.name).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Whether there is anything to tidy: typed text, or foods seen in a photo.
    static func canTidy(_ meal: Meal) -> Bool {
        source(of: meal) != nil || !photoFoods(of: meal).isEmpty
    }

    static func needsTidy(_ meal: Meal) -> Bool {
        meal.tidyNote.isEmpty && canTidy(meal)
    }

    /// Tidies up to 30 lines in one request. Failures are quiet: the lines just show what was typed.
    static func tidy(_ meals: [Meal], in context: ModelContext) async {
        let batch = Array(meals.filter(needsTidy).prefix(30))
        let texts = batch.map { source(of: $0) ?? "" }
        let foods = batch.map(photoFoods(of:))
        guard !batch.isEmpty else { return }
        guard let data = try? await LeoAPI.send("tidy", method: "POST", json: Request(texts: texts, foods: foods), timeout: 30),
              let response = try? JSONDecoder().decode(Response.self, from: data),
              response.tidy.count == batch.count else { return }
        for (meal, (text, tidy)) in zip(batch, zip(texts, response.tidy)) where (source(of: meal) ?? "") == text {
            // Only if the line wasn't edited while the request was out.
            meal.tidyNote = tidy
        }
        try? context.save()
    }
}
