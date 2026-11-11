import SwiftUI

struct LauncherSettingsView: View {
    @ObservedObject var store: LauncherStore
    @Environment(\.dismiss) private var dismiss

    @State private var editingID: UUID?
    @State private var editTitle: String = ""
    @State private var editCommand: String = ""
    @State private var editAppliesTo: LauncherAppliesTo = .folder
    @State private var newTitle: String = ""
    @State private var newCommand: String = ""
    @State private var newAppliesTo: LauncherAppliesTo = .folder

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Open Here Launchers")
                    .font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            List {
                ForEach(store.launchers) { launcher in
                    VStack(alignment: .leading, spacing: 6) {
                        if editingID == launcher.id {
                            TextField("Title", text: $editTitle)
                            TextField("Command ({path} = target path)", text: $editCommand)
                                .font(.system(.body, design: .monospaced))
                            Picker("Applies to", selection: $editAppliesTo) {
                                ForEach(LauncherAppliesTo.allCases) { kind in
                                    Text(kind.title).tag(kind)
                                }
                            }
                            .pickerStyle(.segmented)
                            HStack {
                                Button("Save") {
                                    var updated = launcher
                                    updated.title = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                    updated.command = editCommand
                                    updated.appliesTo = editAppliesTo
                                    store.update(updated)
                                    editingID = nil
                                }
                                .disabled(editTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                          || editCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                Button("Cancel") { editingID = nil }
                            }
                        } else {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(launcher.title).font(.headline)
                                        Text(launcher.appliesTo.title)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(launcher.command)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Button("Edit") {
                                    editingID = launcher.id
                                    editTitle = launcher.title
                                    editCommand = launcher.command
                                    editAppliesTo = launcher.appliesTo
                                }
                                Button(role: .destructive) {
                                    store.remove(id: launcher.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .frame(minHeight: 240)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Add launcher")
                    .font(.headline)
                TextField("Title", text: $newTitle)
                TextField("Command — use {path} for the target", text: $newCommand)
                    .font(.system(.body, design: .monospaced))
                Picker("Applies to", selection: $newAppliesTo) {
                    ForEach(LauncherAppliesTo.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("Example: open -a Terminal \"{path}\"")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Add") {
                        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        let command = newCommand.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !title.isEmpty, !command.isEmpty else { return }
                        store.add(Launcher(title: title, command: command, appliesTo: newAppliesTo))
                        newTitle = ""
                        newCommand = ""
                        newAppliesTo = .folder
                    }
                    .disabled(
                        newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || newCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
            .padding()
        }
        .frame(width: 560, height: 560)
    }
}
