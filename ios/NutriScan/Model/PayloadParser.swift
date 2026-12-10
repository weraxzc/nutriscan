import Foundation

/// A meal read from a QR code, the clipboard, or a nutriscan:// link.
struct ParsedMeal {
    var name: String
    var meal: Meal?
    var at: Date?
    var nut: Nutrition
    var items: [FoodItem]
}

enum PayloadError: LocalizedError {
    case noData, invalid, noNutrients

    var errorDescription: String? {
        switch self {
        case .noData: return "No meal data found."
        case .invalid: return "That doesn't look like valid meal data."
        case .noNutrients: return "No calories or nutrients found."
        }
    }
}

/// Reads meal data. Lenient on purpose: AI assistants don't always follow the format exactly.
/// Accepts a meal object, an array of meals, {"meals": [...]}, text around the JSON,
/// long key names ("calories", "protein"), numbers as strings, and nutriscan://add?... links.
enum PayloadParser {
    static func parse(_ raw: String) throws -> [ParsedMeal] {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if let link = linkComponents(in: text), let meal = fromLink(link) {
            return [meal]
        }

        guard let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }),
              let end = text.lastIndex(where: { $0 == "}" || $0 == "]" }),
              start < end else { throw PayloadError.noData }
        let json = String(text[start...end])
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) else {
            throw PayloadError.invalid
        }

        let list: [Any]
        if let array = object as? [Any] {
            list = array
        } else if let dict = object as? [String: Any], let meals = dict["meals"] as? [Any] {
            list = meals
        } else {
            list = [object]
        }
        let meals = list.compactMap { ($0 as? [String: Any]).flatMap(normalize) }
        if meals.isEmpty { throw PayloadError.noNutrients }
        return meals
    }

    // MARK: Links

    /// Finds nutriscan://add?... or the web app's ...#add&... link inside the text.
    static func linkComponents(in text: String) -> URLComponents? {
        let stop: (Character) -> Bool = { $0.isWhitespace || $0 == ")" || $0 == ">" || $0 == "\"" }
        if let range = text.range(of: "nutriscan://") {
            let link = text[range.lowerBound...].prefix { !stop($0) }
            return URLComponents(string: String(link))
        }
        if let range = text.range(of: "#add&") {
            let query = text[range.upperBound...].prefix { !stop($0) }
            return URLComponents(string: "nutriscan://add?" + query)
        }
        return nil
    }

    static func fromLink(_ components: URLComponents) -> ParsedMeal? {
        var dict: [String: Any] = [:]
        for item in components.queryItems ?? [] {
            guard let value = item.value else { continue }
            dict[item.name] = value.replacingOccurrences(of: "+", with: " ")
        }
        return normalize(dict)
    }

    // MARK: Normalizing

    static func normalize(_ raw: [String: Any]) -> ParsedMeal? {
        var lower: [String: Any] = [:]
        for (key, value) in raw { lower[key.lowercased()] = value }
        if let nested = lower["nutrients"] as? [String: Any] {
            for (key, value) in nested where lower[key.lowercased()] == nil { lower[key.lowercased()] = value }
        }

        var nut = Nutrition()
        for key in NutrientKey.allCases {
            for name in [key.rawValue] + key.aliases {
                if let value = number(lower[name]) {
                    nut[key] = max(0, value)
                    break
                }
            }
        }
        if nut.values.isEmpty { return nil }

        var at: Date?
        for name in ["at", "time", "datetime", "date"] {
            if let text = lower[name] as? String, let date = LocalTime.parse(text) { at = date; break }
        }

        let mealText = (lower["meal"] as? String) ?? (lower["type"] as? String)
        let name = (lower["name"] as? String) ?? (lower["title"] as? String) ?? (lower["description"] as? String) ?? "Meal"

        var items: [FoodItem] = []
        if let list = lower["items"] as? [Any] {
            for element in list.prefix(30) {
                if let text = element as? String {
                    items.append(FoodItem(n: text))
                } else if let array = element as? [Any], let n = array.first.map({ "\($0)" }) {
                    items.append(FoodItem(n: n, q: array.count > 1 ? "\(array[1])" : nil, kcal: array.count > 2 ? number(array[2]) : nil))
                } else if let dict = element as? [String: Any] {
                    let n = (dict["n"] as? String) ?? (dict["name"] as? String) ?? ""
                    guard !n.isEmpty else { continue }
                    let q = (dict["q"] ?? dict["qty"] ?? dict["amount"]).map { "\($0)" }
                    items.append(FoodItem(n: n, q: q, kcal: number(dict["kcal"] ?? dict["calories"])))
                }
            }
        }

        return ParsedMeal(
            name: String(name.prefix(80)),
            meal: mealText.flatMap { Meal(loose: $0) },
            at: at,
            nut: nut,
            items: items
        )
    }

    /// A number from a JSON number or text like "720", "720 kcal" or "12,5".
    static func number(_ value: Any?) -> Double? {
        if let n = value as? NSNumber {
            let d = n.doubleValue
            return d.isFinite ? d : nil
        }
        if let text = value as? String {
            let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            let numeric = cleaned.prefix { "0123456789.-".contains($0) }
            return Double(numeric)
        }
        return nil
    }

    /// Same hash as the web app, so a code logged there is recognized here after importing a backup.
    static func hash(_ text: String) -> String {
        var h: Int32 = 5381
        for unit in text.utf16 { h = (h &<< 5) &+ h &+ Int32(unit) }
        return String(UInt32(bitPattern: h), radix: 36)
    }
}
