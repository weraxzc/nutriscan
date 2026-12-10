import SwiftUI

/// Confirm screen for a scanned/pasted meal, and the edit screen for a logged one.
struct EntryEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: EditorDraft
    @State private var confirmDelete = false

    init(draft: EditorDraft) {
        _draft = State(initialValue: draft)
    }

    private var title: String {
        let base = draft.entryID == nil ? "Add meal" : "Edit meal"
        let day = Day.key(draft.at)
        return day == Day.key(Date()) ? base : "\(base) · \(Day.title(day))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                    Picker("Meal", selection: $draft.meal) {
                        ForEach(Meal.allCases) { meal in Text(meal.rawValue).tag(meal) }
                    }
                    DatePicker("When", selection: $draft.at)
                }

                Section("Nutrition") {
                    ForEach(NutrientKey.allCases) { key in
                        HStack {
                            Text(key.label)
                            Spacer()
                            TextField("0", text: field(key))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 110)
                            Text(key.unit)
                                .foregroundStyle(.secondary)
                                .frame(width: 34, alignment: .leading)
                        }
                    }
                }

                if !draft.items.isEmpty {
                    Section("Items") {
                        ForEach(draft.items, id: \.self) { item in
                            HStack {
                                Text(item.n)
                                if let q = item.q, !q.isEmpty {
                                    Text(q).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let kcal = item.kcal {
                                    Text("\(fmt(kcal)) kcal").foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                            .font(.subheadline)
                        }
                    }
                }

                if draft.entryID != nil {
                    Section {
                        Button("Delete meal", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.save(draft)
                        dismiss()
                    }
                    .bold()
                }
            }
            .confirmationDialog("Delete this meal?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let id = draft.entryID { model.delete(id) }
                    dismiss()
                }
            }
        }
    }

    private func field(_ key: NutrientKey) -> Binding<String> {
        Binding(get: { draft.fields[key] ?? "" }, set: { draft.fields[key] = $0 })
    }
}
