import Foundation

struct MFDSRecordNormalizer: Sendable {
    func candidate(from item: MFDSFoodDTO) -> NutritionMatchCandidate? {
        let foodName = clean(item.foodName)
        guard !foodName.isEmpty,
              !clean(item.foodCode).isEmpty,
              let basis = parseBasis(item.servingSize),
              let energy = parseEnergy(item.energy),
              let carbohydrate = parseGrams(item.carbohydrate),
              let protein = parseGrams(item.protein),
              let fat = parseGrams(item.fat) else {
            return nil
        }
        let values = [energy, carbohydrate, protein, fat]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }

        let category = [item.category1, item.category2, item.category3, item.category4]
            .map(clean).filter { !$0.isEmpty }.joined(separator: " > ")
        return NutritionMatchCandidate(
            id: clean(item.foodCode),
            foodName: foodName,
            representativeName: clean(item.representativeName),
            category: category,
            dataGroup: clean(item.dataGroupName),
            dataClass: clean(item.dataClassName),
            makerName: clean(item.makerName),
            sourceName: clean(item.sourceName).isEmpty ? "식품의약품안전처" : clean(item.sourceName),
            sourceCode: clean(item.sourceCode),
            basis: basis,
            nutritionPerBasis: NutritionFacts(
                energyKcal: energy,
                carbohydrateGrams: carbohydrate,
                proteinGrams: protein,
                fatGrams: fat
            ),
            servingReference: firstNonEmpty(item.servingReference, item.dishServing),
            foodWeight: clean(item.foodWeight),
            dataDate: firstNonEmpty(item.updateDate, item.researchDate),
            score: 0,
            reasons: []
        )
    }

    func parseBasis(_ raw: String) -> NutritionBasis? {
        guard let parsed = parseAmountAndUnit(raw), parsed.amount > 0 else { return nil }
        return NutritionBasis(amount: parsed.amount, unit: parsed.unit)
    }

    func parseEnergy(_ raw: String) -> Double? {
        guard let value = parseNumber(raw) else { return nil }
        if raw.lowercased().contains("kj") { return valid(value / 4.184) }
        return valid(value)
    }

    func parseGrams(_ raw: String) -> Double? {
        guard let value = parseNumber(raw) else { return nil }
        let lower = raw.lowercased()
        if lower.contains("μg") || lower.contains("㎍") || lower.contains("ug") {
            return valid(value / 1_000_000)
        }
        if lower.contains("mg") || lower.contains("㎎") { return valid(value / 1_000) }
        return valid(value)
    }

    private func parseAmountAndUnit(_ raw: String) -> (amount: Double, unit: PortionUnit)? {
        let text = raw.lowercased().replacingOccurrences(of: ",", with: "")
        let pattern = #"(-?\d+(?:\.\d+)?)\s*(kg|mg|g|ml|l)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let numberRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 2), in: text),
              let number = Double(text[numberRange]), number.isFinite else { return nil }
        switch text[unitRange] {
        case "kg": return (number * 1_000, .gram)
        case "mg": return (number / 1_000, .gram)
        case "g": return (number, .gram)
        case "l": return (number * 1_000, .milliliter)
        case "ml": return (number, .milliliter)
        default: return nil
        }
    }

    private func parseNumber(_ raw: String) -> Double? {
        let cleaned = clean(raw)
        guard !cleaned.isEmpty else { return nil }
        let lower = cleaned.lowercased()
        let unavailable = ["-", "n/a", "na", "null", "미량", "tr", "trace"]
        guard !unavailable.contains(lower) else { return nil }
        let pattern = #"-?\d+(?:[.,]\d+)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
              let range = Range(match.range, in: cleaned) else { return nil }
        return Double(cleaned[range].replacingOccurrences(of: ",", with: "."))
    }

    private func valid(_ value: Double) -> Double? {
        value.isFinite && value >= 0 ? value : nil
    }

    private func clean(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func firstNonEmpty(_ values: String...) -> String {
        values.map(clean).first(where: { !$0.isEmpty }) ?? ""
    }
}
