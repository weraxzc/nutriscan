import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var editingGoals = false
    @State private var importing = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(NutrientKey.allCases) { key in
                        LabeledContent(key.label, value: "\(fmt(model.data.goals.value(key))) \(key.unit)")
                    }
                    Button("Edit goals") { editingGoals = true }
                    NavigationLink("Calculate from my body stats") { CalculatorView() }
                } header: {
                    Text("Daily goals")
                } footer: {
                    Text("Changes apply from today on. Past days keep the goals they had.")
                }

                Section {
                    Text(AppModel.claudePrompt)
                        .font(.caption.monospaced())
                        .lineLimit(8)
                        .foregroundStyle(.secondary)
                    Button("Copy prompt", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = AppModel.claudePrompt
                        model.showToast("Prompt copied")
                    }
                } header: {
                    Text("Prompt for Claude")
                } footer: {
                    Text("Paste this into Claude once per chat. Then just describe what you ate.")
                }

                Section {
                    ShareLink(item: model.exportJSONFile()) {
                        Label("Export backup (JSON)", systemImage: "square.and.arrow.up")
                    }
                    ShareLink(item: model.exportCSVFile()) {
                        Label("Export CSV", systemImage: "tablecells")
                    }
                    Button("Import backup", systemImage: "square.and.arrow.down") { importing = true }
                    Button("Delete all data", role: .destructive) { confirmDelete = true }
                } header: {
                    Text("Data")
                } footer: {
                    Text("Moving from the web app? Export a backup there, then import it here. Everything is stored only on this iPhone.")
                }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $editingGoals) { GoalsEditor() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    let count = try model.importBackup(Data(contentsOf: url))
                    model.showToast("Imported \(count) meals")
                } catch {
                    model.showToast("That file is not a NutriScan backup")
                }
            }
            .confirmationDialog("Delete all logged meals and goals from this iPhone? This can't be undone.",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete everything", role: .destructive) { model.deleteAll() }
            }
        }
    }
}

struct GoalsEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var fields: [NutrientKey: String] = [:]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(NutrientKey.allCases) { key in
                        HStack {
                            Text(key.label)
                            Spacer()
                            TextField("0", text: Binding(get: { fields[key] ?? "" }, set: { fields[key] = $0 }))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 110)
                            Text(key.unit)
                                .foregroundStyle(.secondary)
                                .frame(width: 34, alignment: .leading)
                        }
                    }
                } footer: {
                    Text("Changes apply from today on.")
                }
            }
            .navigationTitle("Daily goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var patch: [NutrientKey: Double] = [:]
                        for key in NutrientKey.allCases {
                            let text = (fields[key] ?? "").replacingOccurrences(of: ",", with: ".")
                            if let value = Double(text), value > 0 { patch[key] = value }
                        }
                        model.setGoals(patch)
                        model.showToast("Goals updated from today on")
                        dismiss()
                    }
                    .bold()
                }
            }
            .onAppear {
                fields = EditorDraft.fields(from: model.data.goals)
            }
        }
    }
}
