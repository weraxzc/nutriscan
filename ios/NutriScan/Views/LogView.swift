import SwiftUI

struct LogView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let day = model.day
        let goals = model.goals(for: day)
        let totals = model.totals(on: day)
        let entries = model.entries(on: day)
        let isToday = day >= Day.key(Date())

        NavigationStack {
            List {
                Section {
                    HStack(spacing: 18) {
                        CalorieRing(total: totals.value(.kcal), goal: goals.value(.kcal))
                            .id(day)   // replay the sweep when the day changes
                        VStack(spacing: 10) {
                            ForEach([NutrientKey.p, .c, .f]) { key in
                                MacroBar(key: key, total: totals.value(key), goal: goals.value(key))
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    ForEach([NutrientKey.fib, .sug, .sf, .na]) { key in
                        let total = totals.value(key), goal = goals.value(key)
                        let reached = goal > 0 && total >= goal
                        HStack {
                            Text(key.label)
                            Spacer()
                            Text("\(fmt(total)) / \(fmt(goal)) \(key.unit)")
                                .monospacedDigit()
                                .fontWeight(reached ? .bold : .regular)
                                .foregroundStyle(reached ? (key.isGoalToReach ? Color.goodGreen : Color.warnAmber) : Color.secondary)
                        }
                        .font(.subheadline)
                    }
                }

                Section {
                    if entries.isEmpty {
                        Text("Nothing logged this day. Copy a meal from Claude and tap Paste, or use Scan.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(entries) { entry in
                        Button { model.edit(entry) } label: { EntryRow(entry: entry) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) { model.delete(entry.id) } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                } header: {
                    HStack {
                        Text("Meals")
                        Spacer()
                        // The system Paste button reads the clipboard without the "Allow Paste" prompt.
                        PasteButton(payloadType: String.self) { strings in
                            DispatchQueue.main.async {
                                model.handleIncoming(strings.first ?? "")
                            }
                        }
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .labelStyle(.titleAndIcon)
                    }
                    .textCase(nil)
                }
            }
            .navigationTitle(Day.title(day))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { model.day = Day.shift(day, by: -1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Previous day")
                }
                ToolbarItem(placement: .principal) {
                    Button(Day.title(day)) { model.day = Day.key(Date()) }
                        .font(.headline)
                        .foregroundStyle(.primary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.day = Day.shift(day, by: 1) } label: { Image(systemName: "chevron.right") }
                        .disabled(isToday)
                        .accessibilityLabel("Next day")
                }
            }
        }
    }
}

struct EntryRow: View {
    let entry: Entry

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text("\(entry.meal.rawValue) · \(entry.at.formatted(date: .omitted, time: .shortened)) · P \(fmt(entry.nut.value(.p))) · C \(fmt(entry.nut.value(.c))) · F \(fmt(entry.nut.value(.f)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            (Text(fmt(entry.nut.value(.kcal))).bold() + Text(" kcal").foregroundStyle(.secondary))
                .monospacedDigit()
        }
        .contentShape(Rectangle())
    }
}

/// A macro progress bar. Reaching the goal turns it green (goals to reach) or amber (limits) with a glow.
struct MacroBar: View {
    let key: NutrientKey
    let total: Double
    let goal: Double

    private var reached: Bool { goal > 0 && total >= goal }
    private var glow: Color { key.isGoalToReach ? .goodGreen : .warnAmber }
    private var fraction: Double { goal > 0 ? min(1, total / goal) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(key.label)
                Spacer()
                Text("\(fmt(total)) / \(fmt(goal)) \(key.unit)")
                    .monospacedDigit()
                    .fontWeight(reached ? .bold : .regular)
                    .foregroundStyle(reached ? glow : .secondary)
            }
            .font(.footnote)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule()
                        .fill(reached ? glow : key.color)
                        .frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 7)
            .shadow(color: reached ? glow.opacity(0.9) : .clear, radius: reached ? 5 : 0)
            .animation(.easeOut(duration: 0.5), value: fraction)
        }
    }
}
