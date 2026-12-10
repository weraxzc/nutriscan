import SwiftUI

// MARK: - Nutrients

/// Nutrient keys. Raw values match the QR/paste format and the web app's backup files.
enum NutrientKey: String, CaseIterable, Identifiable, Hashable {
    case kcal, p, c, f, fib, sug, sf, na

    var id: String { rawValue }

    var label: String {
        switch self {
        case .kcal: return "Calories"
        case .p: return "Protein"
        case .c: return "Carbs"
        case .f: return "Fat"
        case .fib: return "Fiber"
        case .sug: return "Sugar"
        case .sf: return "Sat. fat"
        case .na: return "Sodium"
        }
    }

    var unit: String {
        switch self {
        case .kcal: return "kcal"
        case .na: return "mg"
        default: return "g"
        }
    }

    var defaultGoal: Double {
        switch self {
        case .kcal: return 2000
        case .p: return 120
        case .c: return 230
        case .f: return 70
        case .fib: return 30
        case .sug: return 50
        case .sf: return 20
        case .na: return 2300
        }
    }

    /// Other names accepted when parsing meal data.
    var aliases: [String] {
        switch self {
        case .kcal: return ["calories", "cal", "energy"]
        case .p: return ["protein"]
        case .c: return ["carbs", "carbohydrates", "carb"]
        case .f: return ["fat", "total_fat"]
        case .fib: return ["fiber", "fibre"]
        case .sug: return ["sugar", "sugars"]
        case .sf: return ["saturated_fat", "satfat", "sat_fat"]
        case .na: return ["sodium", "salt_mg"]
        }
    }

    /// Goals to reach (glow green) rather than limits to stay under (glow amber).
    var isGoalToReach: Bool { self == .p || self == .fib }

    var color: Color {
        switch self {
        case .p: return .proteinBlue
        case .c: return .carbsPink
        case .f: return .fatPurple
        default: return .teal
        }
    }
}

/// A set of nutrient amounts, stored as a plain JSON object like {"kcal": 720, "p": 42}.
struct Nutrition: Codable, Equatable {
    var values: [String: Double] = [:]

    init(_ values: [String: Double] = [:]) { self.values = values }

    subscript(_ key: NutrientKey) -> Double? {
        get { values[key.rawValue] }
        set { values[key.rawValue] = newValue }
    }

    func value(_ key: NutrientKey) -> Double { values[key.rawValue] ?? 0 }

    static var defaultGoals: Nutrition {
        Nutrition(Dictionary(uniqueKeysWithValues: NutrientKey.allCases.map { ($0.rawValue, $0.defaultGoal) }))
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        // Backups from the web app can contain nulls.
        let raw = (try? container.decode([String: Double?].self)) ?? [:]
        values = raw.compactMapValues { $0 }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }
}

// MARK: - Meals

enum Meal: String, CaseIterable, Codable, Identifiable {
    case breakfast = "Breakfast"
    case lunch = "Lunch"
    case dinner = "Dinner"
    case snack = "Snack"
    case drink = "Drink"

    var id: String { rawValue }

    init?(loose: String) {
        let lower = loose.lowercased()
        let aliases: [String: Meal] = ["beverage": .drink, "drinks": .drink, "snacks": .snack]
        if let meal = aliases[lower] { self = meal; return }
        guard let meal = Meal.allCases.first(where: { $0.rawValue.lowercased() == lower }) else { return nil }
        self = meal
    }

    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        self = Meal(loose: text) ?? .snack
    }

    /// Best guess from the time of day. Drinks are never guessed.
    static func guess(for date: Date) -> Meal {
        switch Calendar.current.component(.hour, from: date) {
        case 4..<11: return .breakfast
        case 11..<15: return .lunch
        case 17..<22: return .dinner
        default: return .snack
        }
    }
}

struct FoodItem: Codable, Equatable, Hashable {
    var n: String
    var q: String?
    var kcal: Double?
}

struct Entry: Codable, Identifiable, Equatable {
    var id: String
    var src: String?
    var name: String
    var meal: Meal
    var at: Date
    var nut: Nutrition
    var items: [FoodItem]

    enum CodingKeys: String, CodingKey { case id, src, name, meal, at, nut, items }

    init(id: String = UUID().uuidString, src: String?, name: String, meal: Meal, at: Date, nut: Nutrition, items: [FoodItem]) {
        self.id = id
        self.src = src
        self.name = name
        self.meal = meal
        self.at = at
        self.nut = nut
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        src = try? c.decodeIfPresent(String.self, forKey: .src)
        name = (try? c.decode(String.self, forKey: .name)) ?? "Meal"
        meal = (try? c.decode(Meal.self, forKey: .meal)) ?? .snack
        let atText = try c.decode(String.self, forKey: .at)
        guard let date = LocalTime.parse(atText) else {
            throw DecodingError.dataCorruptedError(forKey: .at, in: c, debugDescription: "Unreadable date \(atText)")
        }
        at = date
        nut = (try? c.decode(Nutrition.self, forKey: .nut)) ?? Nutrition()
        items = (try? c.decodeIfPresent([FoodItem].self, forKey: .items)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(src, forKey: .src)
        try c.encode(name, forKey: .name)
        try c.encode(meal, forKey: .meal)
        // Same "YYYY-MM-DDTHH:MM" local time as the web app, so backups move both ways.
        try c.encode(LocalTime.string(at), forKey: .at)
        try c.encode(nut, forKey: .nut)
        try c.encode(items, forKey: .items)
    }
}

// MARK: - Goals and profile

/// Goals in effect from a day (YYYY-MM-DD) until the next period starts.
struct GoalPeriod: Codable, Equatable {
    var from: String
    var goals: Nutrition
}

/// Inputs for the goal calculator. Keys match the web app.
struct Profile: Codable, Equatable {
    var sex = "male"
    var units = "metric"
    var age = 35.0
    var weightKg = 75.0
    var heightCm = 175.0
    var activity = "sedentary"
    var goal = "maintain"
    var split = "balanced"

    enum CodingKeys: String, CodingKey { case sex, units, age, weightKg, heightCm, activity, goal, split }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Profile()
        sex = (try? c.decode(String.self, forKey: .sex)) ?? d.sex
        units = (try? c.decode(String.self, forKey: .units)) ?? d.units
        age = (try? c.decode(Double.self, forKey: .age)) ?? d.age
        weightKg = (try? c.decode(Double.self, forKey: .weightKg)) ?? d.weightKg
        heightCm = (try? c.decode(Double.self, forKey: .heightCm)) ?? d.heightCm
        activity = (try? c.decode(String.self, forKey: .activity)) ?? d.activity
        goal = (try? c.decode(String.self, forKey: .goal)) ?? d.goal
        split = (try? c.decode(String.self, forKey: .split)) ?? d.split
    }
}

// MARK: - Saved data

/// Everything the app stores. The same shape as the web app's backup file.
struct AppData: Codable {
    static let goalsSinceStart = "0000-01-01"

    var entries: [Entry] = []
    var goals: Nutrition = .defaultGoals
    var goalHistory: [GoalPeriod] = []
    var profile = Profile()

    enum CodingKeys: String, CodingKey { case entries, goals, goalHistory, profile }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entries = ((try? c.decode([Failable<Entry>].self, forKey: .entries)) ?? []).compactMap(\.value)
        goals = (try? c.decode(Nutrition.self, forKey: .goals)) ?? .defaultGoals
        goalHistory = (try? c.decode([GoalPeriod].self, forKey: .goalHistory)) ?? []
        profile = (try? c.decode(Profile.self, forKey: .profile)) ?? Profile()
    }
}

/// A backup file being imported. Only "entries" is required.
struct ImportFile: Decodable {
    var entries: [Failable<Entry>]
    var goals: Nutrition?
    var goalHistory: [GoalPeriod]?
    var profile: Profile?
}

/// Decodes a value, or nil if that one element is broken, so one bad entry doesn't lose the rest.
struct Failable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

// MARK: - Dates

enum Day {
    /// "YYYY-MM-DD" in the phone's time zone.
    static func key(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(fromKey key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func shift(_ key: String, by days: Int) -> String {
        guard let date = date(fromKey: key),
              let shifted = Calendar.current.date(byAdding: .day, value: days, to: date) else { return key }
        return Self.key(shifted)
    }

    /// "Today", "Yesterday", or a short date like "Mon, Dec 7".
    static func title(_ key: String) -> String {
        let today = Self.key(Date())
        if key == today { return "Today" }
        if key == shift(today, by: -1) { return "Yesterday" }
        guard let date = date(fromKey: key) else { return key }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

enum LocalTime {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = format
        return f
    }

    /// "YYYY-MM-DDTHH:MM" in local time.
    static func string(_ date: Date) -> String { formatter("yyyy-MM-dd'T'HH:mm").string(from: date) }

    static func parse(_ text: String) -> Date? {
        let s = text.trimmingCharacters(in: .whitespaces)
        for format in ["yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            if let d = formatter(format).date(from: s) { return d }
        }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.date(from: s)
    }
}

// MARK: - Formatting and colors

/// Whole number with grouping, e.g. "1,350".
func fmt(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0)))
}

extension Color {
    static let proteinBlue = Color(red: 0.15, green: 0.39, blue: 0.92)
    static let carbsPink = Color(red: 0.86, green: 0.15, blue: 0.47)
    static let fatPurple = Color(red: 0.58, green: 0.20, blue: 0.92)
    static let warnAmber = Color(red: 0.96, green: 0.62, blue: 0.04)
    static let goodGreen = Color(red: 0.09, green: 0.64, blue: 0.29)
}
