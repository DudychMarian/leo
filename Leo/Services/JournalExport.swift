import Foundation
import CoreTransferable
import UniformTypeIdentifiers

/// A CSV snapshot of the journal that can be handed to ShareLink.
nonisolated struct JournalExport: Transferable, Sendable {
    struct Row: Sendable {
        let date: Date
        let kind: String
        let note: String
        let hasPhoto: Bool
        let title: String
        let nutrition: Nutrition
        let foods: [String]
    }

    let rows: [Row]

    @MainActor
    init(meals: [Meal]) {
        rows = meals.sorted { $0.date < $1.date }.map {
            Row(
                date: $0.date,
                kind: $0.kind.title,
                note: $0.note,
                hasPhoto: $0.photo != nil,
                title: $0.title,
                nutrition: $0.nutrition,
                foods: $0.items.map { "\($0.name) (\($0.quantity))" }
            )
        }
    }

    init(rows: [Row]) {
        self.rows = rows
    }

    func csv() -> String {
        let header = ["date", "meal", "title", "note", "foods", "calories", "protein_g", "carbs_g", "fat_g", "has_photo"]
        var lines = [header.joined(separator: ",")]
        for row in rows {
            let fields = [
                row.date.formatted(.iso8601),
                row.kind,
                row.title,
                row.note,
                row.foods.joined(separator: "; "),
                row.foods.isEmpty ? "" : String(Int(row.nutrition.calories.rounded())),
                row.foods.isEmpty ? "" : String(Int(row.nutrition.protein.rounded())),
                row.foods.isEmpty ? "" : String(Int(row.nutrition.carbs.rounded())),
                row.foods.isEmpty ? "" : String(Int(row.nutrition.fat.rounded())),
                row.hasPhoto ? "yes" : "no",
            ]
            lines.append(fields.map(Self.escape).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { export in
            Data(export.csv().utf8)
        }
        .suggestedFileName("Leo Journal.csv")
    }
}
