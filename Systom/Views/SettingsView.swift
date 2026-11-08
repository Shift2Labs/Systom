import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: AppPreferences
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Preview") {
                    Toggle("Show preview panel", isOn: $preferences.showPreviewPanel)
                    Text("When enabled, selecting a text or Markdown file shows its contents beside the list.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Moving files") {
                    Toggle("Confirm before move (drag & drop)", isOn: $preferences.confirmBeforeMove)
                    Text("When off, dropping files onto a folder moves them immediately.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .padding(.bottom, 8)
        }
        .frame(width: 440, height: 320)
    }
}
