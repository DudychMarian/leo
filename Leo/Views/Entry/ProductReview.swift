import SwiftUI

/// After a barcode scan: the product, a choice of serving, how many, what that adds up to,
/// and where the numbers come from.
struct ProductReview: View {
    let code: String
    let product: BarcodeLookup.Product
    let isOwn: Bool
    let onAdd: (BarcodeSheet.Added) -> Void
    let onClose: () -> Void
    let onRescan: () -> Void
    let onEnterByHand: () -> Void

    /// One way to measure the product.
    struct Option: Hashable, Identifiable {
        let id: String
        let title: String
        /// Grams (or ml) in this amount, when known.
        let grams: Double?
        let nutrition: Nutrition
    }

    @State private var selection = "serving"
    @State private var servings = 1.0
    @State private var customAmount = 100.0
    @State private var customUnit = CustomUnit.g
    @State private var isShowingIngredients = false
    @FocusState private var isCustomFocused: Bool

    var body: some View {
        ZStack(alignment: .top) {
            PageBackground()
            ScrollView {
                VStack(spacing: 16) {
                    heroCard
                    if options.count > 1 || canUseCustom {
                        servingCard
                    }
                    servingsCard
                    selectedCard
                    if let details = product.details, details.nutriscore != nil || details.nova != nil {
                        ratingsCard(details)
                    }
                    if let ingredients = product.details?.ingredients {
                        ingredientsCard(ingredients)
                    }
                    sourcesCard
                    somethingOffRow
                }
                .padding(.horizontal, 16)
                .padding(.top, 76)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            header
        }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Button("Close", action: onClose)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .leoGlass(in: .capsule)
            Spacer()
            Text("Review Product")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Add") { onAdd(added) }
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .leoGlass(in: .capsule, tint: .accentColor)
        }
        .buttonStyle(.haptic(.plain))
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    // MARK: Cards

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                productImage
                VStack(alignment: .leading, spacing: 4) {
                    Text(product.name)
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    if let quantity = product.details?.quantity {
                        Text("Pack \(quantity)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Text(isOwn
                 ? "You added this product before. Pick how much you had, then add it."
                 : "Leo found this product's label. Pick the serving that matches what you ate, then add it.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private var productImage: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Group {
            if let url = product.details?.imageUrl.flatMap(URL.init(string:)) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    placeholderImage
                }
            } else {
                placeholderImage
            }
        }
        .frame(width: 84, height: 84)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.08)))
        .accessibilityHidden(true)
    }

    private var placeholderImage: some View {
        ZStack {
            Color.warmPeach.opacity(0.25)
            Image(systemName: "barcode")
                .font(.title)
                .foregroundStyle(Color.accentColor)
        }
    }

    private var servingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("Serving Options")
            Text("Pick the amount to start from. Use a custom amount to type grams yourself.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            ForEach(options) { option in
                optionRow(id: option.id, title: option.title, subtitle: macroLine(option.nutrition))
            }
            if canUseCustom {
                optionRow(id: "custom", title: String(localized: "Custom Amount"), subtitle: selection == "custom" ? nil : String(localized: "Type your own amount in g, oz, ml or fl oz."))
                if selection == "custom" {
                    HStack {
                        TextField("Amount", value: $customAmount, format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.decimalPad)
                            .focused($isCustomFocused)
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 52)
                    .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 16, style: .continuous))
                    Picker("Unit", selection: $customUnit) {
                        ForEach(CustomUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button("Done") { isCustomFocused = false }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func optionRow(id: String, title: String, subtitle: String?) -> some View {
        let isSelected = selection == id
        return Button {
            withAnimation(.snappy) { selection = id }
            if id == "custom" { isCustomFocused = true }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                    if let subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .symbolVariant(isSelected ? .fill : .none)
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.6))
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.haptic(.plain))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var servingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("Number of Servings")
            HStack {
                stepButton("minus", label: "Fewer servings") { servings = max(0.5, servings - 0.5) }
                    .disabled(servings <= 0.5)
                Spacer()
                Text(servings.formatted(.number.precision(.fractionLength(0...1))))
                    .font(.title2.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Spacer()
                stepButton("plus", label: "More servings") { servings = min(20, servings + 0.5) }
            }
            .padding(10)
            .background(Color.primary.opacity(0.04), in: .capsule)
        }
        .card()
    }

    private func stepButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Color.accentColor, in: .circle)
        }
        .buttonStyle(.haptic(.plain))
        .accessibilityLabel(label)
    }

    private var selectedCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Selected Serving")
            Text(amountText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(alignment: .top) {
                stat("Calories", total.calories.rounded0, dot: nil)
                stat("Carbs", grams(total.carbs), dot: .macroCarbs)
                stat("Protein", grams(total.protein), dot: .macroProtein)
                stat("Fat", grams(total.fat), dot: .macroFat)
            }
            if let extras = extraStats, !extras.isEmpty {
                HStack(alignment: .top) {
                    ForEach(extras.indices, id: \.self) { index in
                        stat(extras[index].0, extras[index].1, dot: nil)
                    }
                    ForEach(0..<(4 - extras.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func stat(_ label: LocalizedStringKey, _ value: String, dot: Color?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func ratingsCard(_ details: FoodDatabase.Details) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Ratings")
            HStack(spacing: 12) {
                if let grade = details.nutriscore {
                    rating(title: "Nutri-Score", value: grade.uppercased(), color: Self.nutriscoreColor(grade))
                }
                if let nova = details.nova {
                    rating(title: "Processing", value: "\(nova)", color: Self.novaColor(nova), caption: Self.novaLabel(nova))
                }
            }
            Text("Nutri-Score rates overall nutrition from A (best) to E. NOVA groups foods from 1 (unprocessed) to 4 (ultra-processed).")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func rating(title: LocalizedStringKey, value: String, color: Color, caption: String? = nil) -> some View {
        HStack(spacing: 12) {
            Text(value)
                .font(.title3.bold())
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color, in: .rect(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                if let caption {
                    Text(caption).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func ingredientsCard(_ ingredients: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.snappy) { isShowingIngredients.toggle() }
            } label: {
                HStack {
                    cardTitle("Ingredients")
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isShowingIngredients ? 180 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.haptic(.plain))
            Text(ingredients)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(isShowingIngredients ? nil : 2)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var sourcesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("Where this comes from")
            if isOwn {
                Label("You added this product on this iPhone.", systemImage: "iphone")
                    .font(.subheadline)
            } else {
                ForEach(product.references, id: \.self) { reference in
                    referenceRow(reference)
                }
            }
            Text(sourceFooter)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private func referenceRow(_ reference: FoodDatabase.Reference) -> some View {
        let row = HStack(spacing: 12) {
            if let url = reference.url, let source = Optional(EstimateSource(title: reference.sourceName, url: url)) {
                SourceBadge(source: source)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(reference.sourceName).font(.subheadline.weight(.semibold))
                Text(reference.name).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let per100g = reference.per100g {
                Text("\(per100g.calories.rounded0) kcal / 100 g")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if reference.url != nil {
                Image(systemName: "arrow.up.right")
                    .font(.footnote)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 16, style: .continuous))

        if let link = reference.url.flatMap(URL.init(string:)) {
            Link(destination: link) { row }
                .foregroundStyle(.primary)
                .accessibilityHint("Opens the product page")
        } else {
            row
        }
    }

    private var somethingOffRow: some View {
        VStack(spacing: 10) {
            Button(action: onEnterByHand) {
                HStack(spacing: 14) {
                    Image(systemName: "square.and.pencil")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Something look off?").font(.body.weight(.semibold))
                        Text("Type the numbers from the pack instead")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
                .card()
            }
            .buttonStyle(.haptic(.plain))

            Button("Scan another barcode", systemImage: "barcode.viewfinder", action: onRescan)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .padding(.top, 4)
        }
    }

    private func cardTitle(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.title3.bold())
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Amounts

    /// Every way to measure this product: the label's servings from each database, a single item
    /// in a multipack, 100 g, and the whole pack.
    private var options: [Option] {
        var list = [Option(id: "serving", title: product.servingDescription, grams: product.servingGrams, nutrition: product.perServing)]
        guard let per100g = product.per100g else { return list }

        func add(_ id: String, _ title: String, _ grams: Double) {
            guard grams > 0, !list.contains(where: { $0.grams.map { abs($0 - grams) < 0.5 } ?? false }) else { return }
            list.append(Option(id: id, title: title, grams: grams, nutrition: per100g * (grams / 100)))
        }

        for (index, serving) in product.servings.enumerated() {
            add("db\(index)", serving.name, serving.grams)
        }
        if let pack, pack.count > 1 {
            add("item", String(localized: "1 item (\(Self.amount(pack.each)) \(unitWord))"), pack.each)
        }
        if list.count == 1, product.servingDescription == "100 g" || product.servingGrams == 100 {
            // The label only gives 100 g: that's already the first option.
        } else {
            add("100g", "100 \(unitWord)", 100)
        }
        if let pack, let quantity = product.details?.quantity {
            add("pack", String(localized: "Whole pack (\(quantity))"), pack.total)
        }
        return list
    }

    /// "ml" for drinks, otherwise "g".
    private var unitWord: String { isLiquid ? "ml" : "g" }

    private var isLiquid: Bool {
        let text = (product.details?.quantity ?? product.servingDescription).lowercased()
        return text.range(of: #"\d\s*(ml|cl|l|fl\.? ?oz)\b"#, options: .regularExpression) != nil
    }

    private var canUseCustom: Bool { product.per100g != nil }

    /// What one "serving" is right now, before multiplying by the number of servings.
    private var base: (title: String, grams: Double?, nutrition: Nutrition) {
        if selection == "custom", let per100g = product.per100g {
            let amount = max(customAmount, 0)
            let grams = amount * customUnit.grams
            let title = customUnit.grams == 1
                ? "\(Self.amount(amount)) \(customUnit.label)"
                : "\(Self.amount(amount)) \(customUnit.label) (\(Self.amount(grams)) \(customUnit.isVolume ? "ml" : "g"))"
            return (title, grams, per100g * (grams / 100))
        }
        let option = options.first { $0.id == selection } ?? options[0]
        return (option.title, option.grams, option.nutrition)
    }

    private var total: Nutrition { base.nutrition * servings }

    private var amountText: String {
        servings == 1 ? base.title : "\(servings.formatted(.number.precision(.fractionLength(0...1)))) × \(base.title)"
    }

    /// Sugar, fibre and salt for the chosen amount, when the label gives them per 100 g.
    private var extraStats: [(LocalizedStringKey, String)]? {
        guard let details = product.details, let grams = base.grams else { return nil }
        let factor = grams / 100 * servings
        var list: [(LocalizedStringKey, String)] = []
        if let sugars = details.sugars { list.append(("Sugar", self.grams(sugars * factor))) }
        if let fiber = details.fiber { list.append(("Fibre", self.grams(fiber * factor))) }
        if let saturated = details.saturatedFat { list.append(("Saturates", self.grams(saturated * factor))) }
        if let salt = details.salt { list.append(("Salt", self.grams(salt * factor))) }
        return Array(list.prefix(4))
    }

    private static func amount(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// Items in a multipack and the whole pack, in grams or ml, from text like "330 ml",
    /// "1.5 kg", "5.2 oz" or "6 x 25 g".
    private var pack: (count: Int, each: Double, total: Double)? {
        guard let text = product.details?.quantity?.lowercased().replacingOccurrences(of: ",", with: ".") else { return nil }
        let pattern = /(?:(\d+)\s*[x×]\s*)?(\d+(?:\.\d+)?)\s*(kg|g|ml|cl|l|fl\.? ?oz|oz)\b/
        guard let match = text.firstMatch(of: pattern), let amount = Double(match.2) else { return nil }
        let count = match.1.flatMap { Int($0) } ?? 1
        let factor: Double = switch match.3 {
        case "kg", "l": 1000
        case "cl": 10
        case "oz": 28.3495
        case let unit where unit.hasPrefix("fl"): 29.5735
        default: 1
        }
        let each = amount * factor
        return (count, each, each * Double(count))
    }

    private func grams(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1)))) g"
    }

    private func macroLine(_ n: Nutrition) -> String {
        "\(n.calories.rounded0) kcal · \(grams(n.carbs)) carbs · \(grams(n.protein)) protein · \(grams(n.fat)) fat"
    }

    private var sourceFooter: String {
        var text = String(localized: "Barcode \(code).")
        if isOwn { return text + " " + String(localized: "Your own entry is used before the public databases.") }
        text += " " + String(localized: "Numbers come from the product's nutrition label as recorded in these databases; Leo uses the first.")
        if let updated = product.details?.updated.flatMap(Self.parseDay) {
            text += " " + String(localized: "Last updated \(updated.formatted(date: .abbreviated, time: .omitted)).")
        }
        return text
    }

    // MARK: Saving

    /// The food plus the description, reasoning and sources saved with the entry.
    private var added: BarcodeSheet.Added {
        let item = FoodItem(name: product.name, quantity: amountText, nutrition: total, source: .barcode)

        var description = product.name
        if let quantity = product.details?.quantity { description += String(localized: ", pack size \(quantity)") }
        description += ". " + String(localized: "Logged \(amountText): \(total.calories.rounded0) kcal, \(total.carbs.rounded0) g carbs, \(total.protein.rounded0) g protein, \(total.fat.rounded0) g fat.")
        if let details = product.details {
            var extras: [String] = []
            if let grade = details.nutriscore { extras.append(String(localized: "Nutri-Score \(grade.uppercased())")) }
            if let nova = details.nova { extras.append(String(localized: "NOVA \(nova) (\(Self.novaLabel(nova)))")) }
            if !extras.isEmpty { description += " " + extras.joined(separator: ", ") + "." }
        }

        var reasoning = ""
        if isOwn {
            reasoning = String(localized: "Barcode \(code) matched a product you added yourself, so Leo used your numbers: \(product.perServing.calories.rounded0) kcal per \(product.servingDescription).")
        } else {
            let first = product.references.first?.sourceName ?? String(localized: "a food database")
            reasoning = String(localized: "Leo scanned barcode \(code) and found it in \(first), which records the nutrition label printed on the pack.")
            if let per100g = product.per100g {
                reasoning += " " + String(localized: "The label gives \(per100g.calories.rounded0) kcal per 100 g.")
            }
            reasoning += " " + String(localized: "You picked \(amountText), so \(total.calories.rounded0) kcal.")
            let others = product.references.dropFirst().compactMap { reference -> String? in
                guard let kcal = reference.per100g?.calories else { return nil }
                return String(localized: "\(reference.sourceName) lists \(kcal.rounded0) kcal per 100 g")
            }
            if !others.isEmpty { reasoning += " " + others.joined(separator: "; ") + "." }
            reasoning += " " + String(localized: "Label data is crowd-checked, so it is usually accurate, but recipes change; compare with the pack if something looks off.")
        }

        let sources = product.references.compactMap { reference -> EstimateSource? in
            guard let url = reference.url else { return nil }
            return EstimateSource(title: "\(reference.sourceName): \(reference.name)", url: url)
        }
        return BarcodeSheet.Added(item: item, description: description, reasoning: reasoning, confidence: isOwn ? 0 : 92, sources: sources)
    }

    // MARK: Labels

    private static func parseDay(_ text: String) -> Date? {
        try? Date(text + "T12:00:00Z", strategy: .iso8601)
    }

    static func novaLabel(_ group: Int) -> String {
        switch group {
        case 1: String(localized: "Unprocessed")
        case 2: String(localized: "Culinary ingredient")
        case 3: String(localized: "Processed")
        default: String(localized: "Ultra-processed")
        }
    }

    private static func novaColor(_ group: Int) -> Color {
        switch group {
        case 1: Color(red: 0.0, green: 0.6, blue: 0.3)
        case 2: Color(red: 0.93, green: 0.71, blue: 0.0)
        case 3: Color(red: 0.93, green: 0.49, blue: 0.0)
        default: Color(red: 0.89, green: 0.24, blue: 0.07)
        }
    }

    private static func nutriscoreColor(_ grade: String) -> Color {
        switch grade {
        case "a": Color(red: 0.0, green: 0.51, blue: 0.24)
        case "b": Color(red: 0.52, green: 0.73, blue: 0.18)
        case "c": Color(red: 0.93, green: 0.71, blue: 0.0)
        case "d": Color(red: 0.93, green: 0.49, blue: 0.0)
        default: Color(red: 0.89, green: 0.24, blue: 0.07)
        }
    }
}

/// Units for a custom amount. Volumes are taken as 1 ml ≈ 1 g, as labels do for drinks.
enum CustomUnit: String, CaseIterable, Identifiable {
    case g, oz, ml, flOz

    var id: String { rawValue }

    var label: String {
        switch self {
        case .g: "g"
        case .oz: "oz"
        case .ml: "ml"
        case .flOz: "fl oz"
        }
    }

    var grams: Double {
        switch self {
        case .g, .ml: 1
        case .oz: 28.3495
        case .flOz: 29.5735
        }
    }

    var isVolume: Bool { self == .ml || self == .flOz }
}
