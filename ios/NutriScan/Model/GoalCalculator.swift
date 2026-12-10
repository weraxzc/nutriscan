import SwiftUI

/// BMR (Mifflin-St Jeor) x activity level = TDEE, adjusted for the weight goal, split into macros.
/// Same numbers as the web app.
enum GoalCalculator {
    struct Option: Identifiable {
        let id: String
        let label: String
        let value: Double
    }

    struct Split: Identifiable {
        let id: String
        let label: String
        let p: Double, c: Double, f: Double   // percent of calories
    }

    static let activity: [Option] = [
        Option(id: "sedentary", label: "Sedentary (desk job, little exercise)", value: 1.2),
        Option(id: "light", label: "Lightly active (1–3 days/week)", value: 1.375),
        Option(id: "moderate", label: "Moderately active (3–5 days/week)", value: 1.55),
        Option(id: "very", label: "Very active (6–7 days/week)", value: 1.725),
        Option(id: "extra", label: "Extra active (physical job + training)", value: 1.9),
    ]

    static let weightGoals: [Option] = [
        Option(id: "loss-xl", label: "Fast loss (−1,000 kcal/day)", value: -1000),
        Option(id: "loss", label: "Loss (−500 kcal/day)", value: -500),
        Option(id: "loss-m", label: "Mild loss (−250 kcal/day)", value: -250),
        Option(id: "maintain", label: "Maintain weight", value: 0),
        Option(id: "gain-m", label: "Mild gain (+250 kcal/day)", value: 250),
        Option(id: "gain", label: "Gain (+500 kcal/day)", value: 500),
    ]

    static let splits: [Split] = [
        Split(id: "balanced", label: "Balanced (30 / 40 / 30)", p: 30, c: 40, f: 30),
        Split(id: "lowcarb", label: "Low carb (35 / 20 / 45)", p: 35, c: 20, f: 45),
        Split(id: "highprot", label: "High protein (40 / 30 / 30)", p: 40, c: 30, f: 30),
        Split(id: "lowfat", label: "Low fat (30 / 50 / 20)", p: 30, c: 50, f: 20),
        Split(id: "keto", label: "Keto (25 / 5 / 70)", p: 25, c: 5, f: 70),
    ]

    struct Result {
        let bmr: Double
        let tdee: Double
        let target: Double
        let delta: Double
        let split: Split
        let protein: Double, carbs: Double, fat: Double, fiber: Double
        let floor: Double

        var isBelowFloor: Bool { target < floor }
    }

    static let lbPerKg = 2.20462
    static let cmPerInch = 2.54

    static func calculate(_ profile: Profile) -> Result {
        let factor = activity.first { $0.id == profile.activity }?.value ?? 1.2
        let delta = weightGoals.first { $0.id == profile.goal }?.value ?? 0
        let split = splits.first { $0.id == profile.split } ?? splits[0]
        let male = profile.sex == "male"
        let bmr = 10 * profile.weightKg + 6.25 * profile.heightCm - 5 * profile.age + (male ? 5 : -161)
        let tdee = bmr * factor
        let target = (tdee + delta).rounded()
        return Result(
            bmr: bmr.rounded(),
            tdee: tdee.rounded(),
            target: target,
            delta: delta,
            split: split,
            protein: (target * split.p / 100 / 4).rounded(),
            carbs: (target * split.c / 100 / 4).rounded(),
            fat: (target * split.f / 100 / 9).rounded(),
            fiber: (target / 1000 * 14).rounded(),
            floor: male ? 1500 : 1200
        )
    }

    /// e.g. "about 0.5 lb/week loss"
    static func pace(_ result: Result, units: String) -> String {
        guard result.delta != 0 else { return "Eat this much to keep your weight steady." }
        let perWeek = abs(result.delta) * 7
        let amount = units == "metric"
            ? String(format: "%.2g kg/week", perWeek / 7700)
            : String(format: "%.1f lb/week", perWeek / 3500)
        let kind = result.delta < 0 ? "loss" : "gain"
        return "\(result.delta < 0 ? "Deficit" : "Surplus") of \(fmt(abs(result.delta))) kcal/day (about \(amount) \(kind))."
    }
}
