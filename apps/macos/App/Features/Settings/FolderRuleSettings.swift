import SwiftUI
import CloakToolsCore

struct FolderRuleSettings: View {
    let model: AppModel
    @State private var removing: OptimizationFolderRule?
    @State private var edit: OptimizationFolderRule?
    var body: some View {
        ForEach(model.preferences.folderRules) { rule in
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(rule.folder.lastPathComponent).help(rule.folder.path)
                    Text(rule.kind.rawValue + " · " + (rule.recipeID == nil ? "Standard" : model.exportRecipes.first { $0.id == rule.recipeID }?.title ?? "Missing recipe"))
                        .font(.caption).foregroundStyle(.secondary)
                    if let status = model.automaticOptimization.ruleStatus[rule.id] { Text(status).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                RowActionsMenu(title: "Actions for " + rule.folder.lastPathComponent) {
                    Button("Edit Rule…") { edit = rule }
                    Button("Remove Folder Rule…", role: .destructive) { removing = rule }
                }
            }
        }
        Button("Add Folder Rule…") {
            chooseFinderFolder("Choose a folder to watch", prompt: "Choose Folder") { url in edit = .init(folder: url) }
        }
        if model.preferences.optimizeCopiedImages || !model.preferences.folderRules.isEmpty || model.preferences.automationPaused {
            Button(model.preferences.automationPaused ? "Resume Automation" : "Pause Automation") {
                model.update { $0.automationPaused.toggle() }
            }
        }
        Text("New matching files are saved in Optimized Copies. Existing files stay in place.")
            .font(.caption).foregroundStyle(.secondary)
            .confirmationDialog("Remove this folder rule?", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), presenting: removing) { rule in
                Button("Remove Folder Rule", role: .destructive) {
                    model.update { $0.folderRules.removeAll { $0.id == rule.id } }
                }
                Button("Cancel", role: .cancel) {}
            } message: { rule in
                Text("CloakTools will stop watching “\(rule.folder.lastPathComponent)” and remove its saved rule.")
            }
            .sheet(item: $edit) { FolderRuleEditor(model: model, draft: $0) }
    }
}

private struct FolderRuleEditor: View {
    let model: AppModel
    @State var draft: OptimizationFolderRule
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DialogHeading(title: "Folder rule", subtitle: "Choose which new files to process.", symbol: "folder.badge.gearshape")
            LabeledContent("Folder") {
                Button(draft.folder.lastPathComponent) {
                    chooseFinderFolder("Choose a folder to watch", startingAt: draft.folder) { folder in draft.folder = folder }
                }.help(draft.folder.path)
            }
            Picker("File type", selection: $draft.kind) {
                ForEach(OptimizationFileKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Recipe", selection: $draft.recipeID) {
                Text("Standard").tag(nil as UUID?)
                ForEach(model.exportRecipes) { recipe in
                    if case .optimize = recipe.options { Text(recipe.title).tag(Optional(recipe.id)) }
                }
                if let id = draft.recipeID, !model.exportRecipes.contains(where: { $0.id == id }) { Text("Missing recipe").tag(Optional(id)) }
            }
            OperationFeedback(error: error)
            DialogFooter {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).modifier(DialogActionStyle())
            } actions: {
                Button("Save Rule") {
                    do { try model.saveFolderRule(draft); dismiss() } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).modifier(DialogActionStyle(prominent: true))
            }
        }.padding(20).frame(width: 440)
            .onChange(of: draft) { error = nil }
    }
}
