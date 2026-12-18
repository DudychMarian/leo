import SwiftUI

struct MealRow: View {
    let meal: Meal

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MealThumbnail(data: meal.thumbnail, kind: meal.kind, size: 64)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(meal.displayTitle)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    if meal.hasNutrition {
                        Text("\(meal.nutrition.calories.rounded0) kcal")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    }
                }
                HStack(spacing: 4) {
                    Text(meal.kind.title)
                    Text("·")
                    Text(meal.date, format: .dateTime.hour().minute())
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                if meal.hasNutrition {
                    MacroLine(nutrition: meal.nutrition, showsCalories: false)
                } else if !meal.note.isEmpty {
                    Text(meal.note)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct MealThumbnail: View {
    let data: Data?
    let kind: MealKind
    var size: CGFloat = 64

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    kind.color.opacity(0.15)
                    Image(systemName: kind.symbol)
                        .font(.title2)
                        .foregroundStyle(kind.color)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}
