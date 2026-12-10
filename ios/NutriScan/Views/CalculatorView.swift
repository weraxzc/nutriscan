import SwiftUI
import Charts

/// Goal calculator: BMR x activity = TDEE, adjusted for the weight goal, split into macros.
struct CalculatorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private struct Slice: Identifiable {
        let id: String
        let grams: Double
        let percent: Double
        let color: Color
    }

    var body: some View {
        @Bindable var model = model
        let profile = model.data.profile
        let metric = profile.units == "metric"
        let r = GoalCalculator.calculate(profile)
        let slices = [
            Slice(id: "Protein", grams: r.protein, percent: r.split.p, color: .proteinBlue),
            Slice(id: "Carbohydrates", grams: r.carbs, percent: r.split.c, color: .carbsPink),
            Slice(id: "Fat", grams: r.fat, percent: r.split.f, color: .fatPurple),
        ]

        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Daily calorie target").font(.footnote).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(fmt(r.target)).font(.system(size: 34, weight: .bold)).monospacedDigit()
                        Text("kcal").foregroundStyle(.secondary)
                        Text(deltaText(r.delta))
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(Color.teal.opacity(0.15), in: Capsule())
                            .foregroundStyle(.teal)
                    }
                    Text(GoalCalculator.pace(r, units: profile.units)).font(.footnote).foregroundStyle(.secondary)
                    if r.isBelowFloor {
                        Text("This is below \(fmt(r.floor)) kcal/day, which is hard to get enough nutrients from. Consider a milder goal or talk to a doctor.")
                            .font(.footnote).foregroundStyle(.red)
                    }
                }
                LabeledContent("TDEE (maintenance)", value: "\(fmt(r.tdee)) kcal")
                LabeledContent("BMR (resting)", value: "\(fmt(r.bmr)) kcal")
            } footer: {
                Text("Your daily burn (TDEE) is your resting rate (BMR) times your activity level. Your target adjusts that for your weight goal, then splits it into protein, carbs and fat.")
            }

            Section("About you") {
                Picker("Biological sex", selection: $model.data.profile.sex) {
                    Text("Male").tag("male")
                    Text("Female").tag("female")
                }
                .pickerStyle(.segmented)
                Picker("Units", selection: $model.data.profile.units) {
                    Text("Metric (kg, cm)").tag("metric")
                    Text("Imperial (lb, in)").tag("imperial")
                }
                .pickerStyle(.segmented)
                sliderRow("Age", value: $model.data.profile.age, range: 15...90, display: "\(Int(profile.age)) yrs")
                sliderRow("Weight", value: weightBinding(metric: metric), range: weightRange(metric: metric),
                          display: weightText(profile))
                sliderRow("Height", value: heightBinding(metric: metric), range: heightRange(metric: metric),
                          display: heightText(profile))
            }

            Section("Plan") {
                Picker("Activity level", selection: $model.data.profile.activity) {
                    ForEach(GoalCalculator.activity) { Text($0.label).tag($0.id) }
                }
                Picker("Weight goal", selection: $model.data.profile.goal) {
                    ForEach(GoalCalculator.weightGoals) { Text($0.label).tag($0.id) }
                }
                Picker("Macro split", selection: $model.data.profile.split) {
                    ForEach(GoalCalculator.splits) { Text($0.label).tag($0.id) }
                }
            }

            Section("Macro budget") {
                HStack(spacing: 24) {
                    Chart(slices) { slice in
                        SectorMark(angle: .value("Share", slice.percent), innerRadius: .ratio(0.62), angularInset: 1.5)
                            .foregroundStyle(slice.color)
                    }
                    .chartLegend(.hidden)
                    .frame(width: 130, height: 130)
                    .overlay {
                        VStack(spacing: 0) {
                            Text("Target").font(.caption).foregroundStyle(.secondary)
                            Text(fmt(r.target)).font(.title3.bold()).monospacedDigit()
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(slices) { slice in
                            VStack(alignment: .leading, spacing: 1) {
                                Label {
                                    Text(slice.id).font(.subheadline)
                                } icon: {
                                    Circle().fill(slice.color).frame(width: 10, height: 10)
                                }
                                (Text("\(fmt(slice.grams)) g").bold() + Text("  \(fmt(slice.percent))%").foregroundStyle(.secondary))
                                    .font(.subheadline)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                Button {
                    model.applyCalculator()
                    dismiss()
                } label: {
                    Text("Use these as my daily goals").frame(maxWidth: .infinity).bold()
                }
                .buttonStyle(.borderedProminent)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text("Sets calories, protein, carbs, fat and fiber (14 g per 1,000 kcal). These are estimates, not medical advice.")
            }
        }
        .navigationTitle("Calculate my goals")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: model.data.profile) { model.persist() }
    }

    private func sliderRow(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, display: String) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(label)
                Spacer()
                Text(display).bold().monospacedDigit()
            }
            Slider(value: value, in: range, step: 1)
        }
    }

    // Weight and height are stored in kg/cm; sliders show the chosen units.
    private func deltaText(_ delta: Double) -> String {
        if delta == 0 { return "maintenance" }
        return delta < 0 ? "−\(fmt(-delta)) deficit" : "+\(fmt(delta)) surplus"
    }

    private func weightBinding(metric: Bool) -> Binding<Double> {
        Binding(
            get: { metric ? model.data.profile.weightKg : model.data.profile.weightKg * GoalCalculator.lbPerKg },
            set: { newValue in model.data.profile.weightKg = metric ? newValue : newValue / GoalCalculator.lbPerKg })
    }

    private func heightBinding(metric: Bool) -> Binding<Double> {
        Binding(
            get: { metric ? model.data.profile.heightCm : model.data.profile.heightCm / GoalCalculator.cmPerInch },
            set: { newValue in model.data.profile.heightCm = metric ? newValue : newValue * GoalCalculator.cmPerInch })
    }

    private func weightRange(metric: Bool) -> ClosedRange<Double> { metric ? 35...200 : 80...440 }
    private func heightRange(metric: Bool) -> ClosedRange<Double> { metric ? 120...220 : 48...87 }

    private func weightText(_ profile: Profile) -> String {
        if profile.units == "metric" { return "\(Int(profile.weightKg.rounded())) kg" }
        return "\(Int((profile.weightKg * GoalCalculator.lbPerKg).rounded())) lb"
    }

    private func heightText(_ profile: Profile) -> String {
        if profile.units == "metric" { return "\(Int(profile.heightCm.rounded())) cm" }
        return feetInches(profile.heightCm)
    }

    private func feetInches(_ cm: Double) -> String {
        let inches = Int((cm / GoalCalculator.cmPerInch).rounded())
        return "\(inches / 12)′\(inches % 12)″"
    }
}
