import SwiftUI
import Observation

enum AppTab: Hashable { case log, scan, settings }

/// A meal being added or edited in the confirm screen.
struct EditorDraft: Identifiable {
    let id = UUID()
    var entryID: String?          // nil when adding a new meal
    var src: String?              // hash of the scanned/pasted data, for duplicate detection
    var name: String
    var meal: Meal
    var at: Date
    var fields: [NutrientKey: String]
    var items: [FoodItem]

    init(new parsed: ParsedMeal, at: Date, src: String) {
        entryID = nil
        self.src = src
        name = parsed.name
        meal = parsed.meal ?? .guess(for: at)
        self.at = at
        fields = EditorDraft.fields(from: parsed.nut)
        items = parsed.items
    }

    init(entry: Entry) {
        entryID = entry.id
        src = entry.src
        name = entry.name
        meal = entry.meal
        at = entry.at
        fields = EditorDraft.fields(from: entry.nut)
        items = entry.items
    }

    static func fields(from nut: Nutrition) -> [NutrientKey: String] {
        var out: [NutrientKey: String] = [:]
        for key in NutrientKey.allCases {
            guard let v = nut[key] else { continue }
            let rounded = (v * 10).rounded() / 10
            out[key] = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        }
        return out
    }
}

/// Scanned data that was already logged once; waiting for the person to confirm.
struct PendingImport {
    let meals: [ParsedMeal]
    let hash: String
    let existingName: String
}

@Observable
final class AppModel {
    var data: AppData
    var day: String = Day.key(Date())
    var tab: AppTab = .log
    var editing: EditorDraft? = nil
    var pendingDuplicate: PendingImport? = nil
    var toast: String? = nil

    @ObservationIgnored private var toastID = 0
    private let fileURL: URL

    init() {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("nutriscan.json")
        fileURL = url
        if let raw = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(AppData.self, from: raw) {
            data = saved
        } else {
            data = AppData()
        }
        normalize()
    }

    // MARK: Saving

    func persist() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let raw = try? encoder.encode(data) else { return }
        try? raw.write(to: fileURL, options: .atomic)
    }

    private func normalize() {
        var goals = Nutrition.defaultGoals
        for (k, v) in data.goals.values { goals.values[k] = v }
        data.goals = goals
        if data.goalHistory.isEmpty {
            data.goalHistory = [GoalPeriod(from: AppData.goalsSinceStart, goals: data.goals)]
        }
        data.goalHistory.sort { $0.from < $1.from }
    }

    // MARK: Days and totals

    func entries(on day: String) -> [Entry] {
        data.entries.filter { Day.key($0.at) == day }.sorted { $0.at < $1.at }
    }

    func totals(on day: String) -> Nutrition {
        var total = Nutrition()
        for entry in entries(on: day) {
            for key in NutrientKey.allCases { total[key] = total.value(key) + entry.nut.value(key) }
        }
        return total
    }

    /// Goals that were in effect on a day.
    func goals(for day: String) -> Nutrition {
        var found = data.goalHistory.first
        for period in data.goalHistory where period.from <= day { found = period }
        var goals = Nutrition.defaultGoals
        for (k, v) in (found?.goals ?? data.goals).values { goals.values[k] = v }
        return goals
    }

    /// Change the current goals. Applies from today on; earlier days keep their goals.
    func setGoals(_ patch: [NutrientKey: Double]) {
        for (key, value) in patch where value > 0 { data.goals[key] = value }
        let today = Day.key(Date())
        var history = data.goalHistory.filter { $0.from != today }
        let before = history.filter { $0.from < today }.last
        if before?.goals != data.goals { history.append(GoalPeriod(from: today, goals: data.goals)) }
        data.goalHistory = history.sorted { $0.from < $1.from }
        persist()
    }

    // MARK: Adding meals

    /// Handles text from a QR code, the clipboard, or a link. Returns false if it wasn't meal data.
    @discardableResult
    func handleIncoming(_ text: String) -> Bool {
        let meals: [ParsedMeal]
        do {
            meals = try PayloadParser.parse(text)
        } catch {
            showToast(error.localizedDescription)
            return false
        }
        let hash = PayloadParser.hash(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if let existing = data.entries.first(where: { $0.src == hash }) {
            pendingDuplicate = PendingImport(meals: meals, hash: hash, existingName: existing.name)
        } else {
            proceed(meals, hash: hash)
        }
        return true
    }

    func proceed(_ meals: [ParsedMeal], hash: String) {
        let fallback = defaultMealTime()
        if meals.count == 1, let meal = meals.first {
            editing = EditorDraft(new: meal, at: meal.at ?? fallback, src: hash)
        } else {
            for meal in meals {
                let at = meal.at ?? fallback
                data.entries.append(Entry(src: hash, name: meal.name, meal: meal.meal ?? .guess(for: at),
                                          at: at, nut: meal.nut, items: meal.items))
            }
            persist()
            day = Day.key(meals.first?.at ?? fallback)
            tab = .log
            showToast("Logged \(meals.count) meals")
        }
    }

    /// When incoming data has no time: now, unless the Log shows a past day. Then that day at the
    /// current clock time, or 9 PM between midnight and 4 AM (logging last night's dinner late).
    func defaultMealTime() -> Date {
        let now = Date()
        guard day < Day.key(now), let date = Day.date(fromKey: day) else { return now }
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let minute = cal.component(.minute, from: now)
        let lateNight = hour < 4
        return cal.date(bySettingHour: lateNight ? 21 : hour, minute: lateNight ? 0 : minute, second: 0, of: date) ?? date
    }

    func edit(_ entry: Entry) { editing = EditorDraft(entry: entry) }

    func save(_ draft: EditorDraft) {
        var nut = Nutrition()
        for key in NutrientKey.allCases {
            let text = (draft.fields[key] ?? "").replacingOccurrences(of: ",", with: ".")
            if let value = Double(text.trimmingCharacters(in: .whitespaces)), value >= 0 { nut[key] = value }
        }
        let trimmed = draft.name.trimmingCharacters(in: .whitespaces)
        let name = trimmed.isEmpty ? "Meal" : trimmed
        if let id = draft.entryID, let i = data.entries.firstIndex(where: { $0.id == id }) {
            data.entries[i].name = name
            data.entries[i].meal = draft.meal
            data.entries[i].at = draft.at
            data.entries[i].nut = nut
            showToast("Saved")
        } else {
            data.entries.append(Entry(src: draft.src, name: name, meal: draft.meal, at: draft.at, nut: nut, items: draft.items))
            showToast("Logged \(fmt(nut.value(.kcal))) kcal")
        }
        persist()
        day = Day.key(draft.at)
        tab = .log
    }

    func delete(_ id: String) {
        data.entries.removeAll { $0.id == id }
        persist()
        showToast("Deleted")
    }

    // MARK: Goal calculator

    func applyCalculator() {
        let r = GoalCalculator.calculate(data.profile)
        setGoals([.kcal: r.target, .p: r.protein, .c: r.carbs, .f: r.fat, .fib: r.fiber])
        showToast("Goals set from today: \(fmt(r.target)) kcal/day")
    }

    // MARK: Backups

    /// Imports a backup from this app or the NutriScan web app. Returns how many meals were new.
    func importBackup(_ raw: Data) throws -> Int {
        let file = try JSONDecoder().decode(ImportFile.self, from: raw)
        let known = Set(data.entries.map(\.id))
        let fresh = file.entries.compactMap(\.value).filter { !known.contains($0.id) }
        data.entries.append(contentsOf: fresh)
        if let history = file.goalHistory, !history.isEmpty {
            let have = Set(data.goalHistory.map(\.from))
            data.goalHistory += history.filter { !have.contains($0.from) }
            data.goalHistory.sort { $0.from < $1.from }
            if let goals = file.goals { for (k, v) in goals.values { data.goals.values[k] = v } }
        } else if let goals = file.goals {
            var patch: [NutrientKey: Double] = [:]
            for key in NutrientKey.allCases { if let v = goals[key] { patch[key] = v } }
            setGoals(patch)
        }
        if let profile = file.profile { data.profile = profile }
        persist()
        return fresh.count
    }

    func exportJSONFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nutriscan-backup-\(Day.key(Date())).json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(data).write(to: url, options: .atomic)
        return url
    }

    func exportCSVFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nutriscan-\(Day.key(Date())).csv")
        func quote(_ s: String) -> String {
            s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var lines = [(["date", "time", "meal", "name"] + NutrientKey.allCases.map { "\($0.rawValue)_\($0.unit)" }).joined(separator: ",")]
        for entry in data.entries.sorted(by: { $0.at < $1.at }) {
            let stamp = LocalTime.string(entry.at)
            let cells = [String(stamp.prefix(10)), String(stamp.suffix(5)), entry.meal.rawValue, entry.name]
                + NutrientKey.allCases.map { key in entry.nut[key].map { String($0) } ?? "" }
            lines.append(cells.map(quote).joined(separator: ","))
        }
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func deleteAll() {
        data = AppData()
        normalize()
        persist()
        showToast("All data deleted")
    }

    // MARK: Toast

    func showToast(_ message: String) {
        toastID += 1
        let id = toastID
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            if self?.toastID == id { self?.toast = nil }
        }
    }

    // MARK: Prompt

    static let claudePrompt = """
    You are my nutrition logger. Whenever I describe something I ate, estimate its nutrition and give me the data for my NutriScan app.

    For each meal:
    1. Briefly list your assumptions (portion sizes, cooking method).
    2. Build ONE line of minified JSON in exactly this format (numbers only, no units, round to whole numbers):
    {"v":1,"name":"<short meal name>","meal":"<Breakfast|Lunch|Dinner|Snack|Drink>","kcal":0,"p":0,"c":0,"f":0,"fib":0,"sug":0,"sf":0,"na":0,"items":[{"n":"<food>","q":"<amount>","kcal":0}]}
       p = protein g, c = carbs g, f = fat g, fib = fiber g, sug = sugar g, sf = saturated fat g, na = sodium mg.
       Use "Drink" for a drink on its own (coffee, smoothie, juice, beer); a drink that is part of a meal goes in that meal.
       Add "at":"YYYY-MM-DDTHH:MM" only if I tell you when I ate. Leave out "meal" if unclear.
       Keep it short: at most 8 items and short item names.
    3. Put that JSON in a code block, so I can copy it with one tap.
    4. Under it, give me a link in this form, with spaces written as %20:
       nutriscan://add?name=Chicken%20bowl&meal=Lunch&kcal=720&p=42&c=78&f=24&fib=11&sug=6&sf=8&na=1350
    5. Generate a QR code image that encodes the same JSON (for example with Python's qrcode library), for when I'm on another device.

    If I correct you ("it was a large portion"), give me new data.
    """
}
