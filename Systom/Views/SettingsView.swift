import SwiftUI
#if canImport(SystomSyntax)
import SystomSyntax
#endif

enum SettingsTab: String, Hashable, CaseIterable, Identifiable {
    case general
    case openWith
    case preview

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .openWith: return "Open With"
        case .preview: return "Preview"
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "gearshape"
        case .openWith: return "hammer"
        case .preview: return "doc.text.magnifyingglass"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var launchers: LauncherStore
    var initialTab: SettingsTab = .openWith

    @ObservedObject private var formatters = FormatterStore.shared
    @ObservedObject private var locationsStore = LocationsStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: SettingsTab = .openWith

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

            TabView(selection: $selectedTab) {
                SettingsGeneralTab(
                    preferences: preferences,
                    locationsStore: locationsStore
                )
                .tabItem {
                    Label(SettingsTab.general.title, systemImage: SettingsTab.general.systemImage)
                }
                .tag(SettingsTab.general)

                SettingsOpenWithTab(
                    preferences: preferences,
                    launchers: launchers
                )
                .tabItem {
                    Label(SettingsTab.openWith.title, systemImage: SettingsTab.openWith.systemImage)
                }
                .tag(SettingsTab.openWith)

                SettingsPreviewTab(
                    preferences: preferences,
                    formatters: formatters
                )
                .tabItem {
                    Label(SettingsTab.preview.title, systemImage: SettingsTab.preview.systemImage)
                }
                .tag(SettingsTab.preview)
            }
        }
        .frame(minWidth: 600, minHeight: 480)
        .frame(width: 640, height: 540)
        .onAppear { selectedTab = initialTab }
    }
}

// MARK: - General

private struct SettingsGeneralTab: View {
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var locationsStore: LocationsStore

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $preferences.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                Text("System follows macOS Light/Dark. Light and Dark lock Systom.IO to that look.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                SyntaxPaletteEditor(preferences: preferences)
            } header: {
                Text("Syntax colors")
            } footer: {
                Text("Overrides apply to the Light and Dark themes independently. Reset restores the built-in palette for the selected theme.")
                    .font(.caption)
            }

            Section("Moving & deleting") {
                Toggle("Confirm before move (drag & drop)", isOn: $preferences.confirmBeforeMove)
                Text("When off, dropping files onto a folder moves them immediately.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Confirm before delete", isOn: $preferences.confirmBeforeDelete)
                Text("When off, Delete / ⌘⌫ moves items to Trash immediately. ⌘Z puts them back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                if locationsStore.hiddenLocationPaths.isEmpty {
                    Text("No hidden Locations. Right-click a Locations row in the sidebar and choose Hide from Sidebar.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(locationsStore.hiddenLocationPaths.sorted(), id: \.self) { path in
                        HStack(alignment: .firstTextBaseline) {
                            Text(path)
                                .lineLimit(2)
                                .truncationMode(.middle)
                            Spacer()
                            Button("Show") {
                                locationsStore.unhide(path)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    Button("Restore All Hidden Locations") {
                        locationsStore.unhideAll()
                    }
                }
            } header: {
                Text("Hidden Locations")
            } footer: {
                Text("Hidden entries stay out of the sidebar Locations list until you restore them here or via Show Hidden Locations.")
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Open With

private struct SettingsOpenWithTab: View {
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var launchers: LauncherStore

    var body: some View {
        Form {
            Section {
                LauncherEditorContent(store: launchers)
            } header: {
                Text("Custom Launchers")
            } footer: {
                Text("Open With / Open Here apps. Use the arrows to reorder. Use {path} for the target file or folder.")
                    .font(.caption)
            }

            Section {
                Picker("Default terminal", selection: $preferences.preferredTerminal) {
                    ForEach(TerminalApp.allCases) { app in
                        Text(app.title).tag(app)
                    }
                }
                Toggle(
                    "Load CLAUDE.md from added directories",
                    isOn: $preferences.loadClaudeMDFromAddedDirectories
                )
                Text(
                    "When enabled, Claude Code launches set "
                        + "CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD=1 so CLAUDE.md files "
                        + "in --add-dir folders are loaded."
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                Text(
                    "VS Code harness: the first time you open a Systom.IO-generated workspace, "
                        + "trust the folder under Application Support/Systom/workspaces and "
                        + "enable task.allowAutomaticTasks so the folderOpen Claude Code task runs."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } header: {
                Text("AI Harness")
            }

            Section {
                Stepper(
                    value: $preferences.openWithHistoryRetentionDays,
                    in: 0...365,
                    step: 1
                ) {
                    Text(
                        preferences.openWithHistoryRetentionDays == 0
                            ? "Retention: never age out"
                            : "Retention: \(preferences.openWithHistoryRetentionDays) days"
                    )
                }
                Stepper(
                    value: $preferences.openWithHistoryMaxUnpinned,
                    in: 5...200,
                    step: 5
                ) {
                    Text("Max unpinned entries: \(preferences.openWithHistoryMaxUnpinned)")
                }
                Text("Pinned history entries never age out or count toward the unpinned cap.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Open With History")
            }
        }
        .formStyle(.grouped)
        .onChange(of: preferences.openWithHistoryRetentionDays) { _, days in
            OpenWithHistoryStore.shared.retentionDays = days
        }
        .onChange(of: preferences.openWithHistoryMaxUnpinned) { _, maxEntries in
            OpenWithHistoryStore.shared.maxUnpinnedEntries = maxEntries
        }
    }
}

// MARK: - Preview

private struct SettingsPreviewTab: View {
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var formatters: FormatterStore

    var body: some View {
        Form {
            Section("Preview") {
                Toggle("Show preview panel", isOn: $preferences.showPreviewPanel)
                Text("When enabled, selecting a text or Markdown file shows its contents beside the list.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(Array(formatters.formatters.enumerated()), id: \.element.id) { index, formatter in
                    FormatterEditorRow(
                        formatter: formatterBinding(for: formatter.id),
                        canMoveUp: index > 0,
                        canMoveDown: index < formatters.formatters.count - 1,
                        onMoveUp: { formatters.move(id: formatter.id, direction: -1) },
                        onMoveDown: { formatters.move(id: formatter.id, direction: 1) },
                        onDelete: { formatters.remove(id: formatter.id) }
                    )
                }

                HStack {
                    Button("Add Formatter") {
                        formatters.add(ContentFormatter.makeNodeJSONExample())
                    }
                    Button("Add Empty Command") {
                        formatters.add(
                            ContentFormatter(
                                name: "Custom",
                                kind: .command,
                                command: "cat",
                                syntax: nil,
                                matchPatterns: []
                            )
                        )
                    }
                }
            } header: {
                Text("Formatters")
            } footer: {
                Text(
                    "Built-ins ship with Systom.IO. Command formatters read file contents on stdin "
                        + "and must print the formatted result on stdout. Use {path} for the file path. "
                        + "Match patterns (one regex per line) associate the formatter with file types."
                )
                .font(.caption)
            }

            Section {
                if preferences.previewFileRules.isEmpty {
                    Text("No override rules. Formatter match patterns and built-in extensions still apply.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(preferences.previewFileRules.enumerated()), id: \.element.id) { index, rule in
                        PreviewFileRuleRow(
                            rule: ruleBinding(for: rule.id),
                            formatters: formatters.formatters,
                            canMoveUp: index > 0,
                            canMoveDown: index < preferences.previewFileRules.count - 1,
                            onMoveUp: { preferences.movePreviewFileRule(id: rule.id, direction: -1) },
                            onMoveDown: { preferences.movePreviewFileRule(id: rule.id, direction: 1) },
                            onDelete: { preferences.removePreviewFileRule(id: rule.id) }
                        )
                    }
                }

                Button("Add Rule") {
                    preferences.addPreviewFileRule(
                        pattern: #"(?i)\.example$"#,
                        treatment: .formatter,
                        formatterID: ContentFormatter.jsonID
                    )
                }
            } header: {
                Text("Preview file rules")
            } footer: {
                Text("Optional overrides. First enabled rule wins, then formatter match patterns, then built-ins.")
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
    }

    private func formatterBinding(for id: UUID) -> Binding<ContentFormatter> {
        Binding(
            get: {
                formatters.formatter(id: id)
                    ?? ContentFormatter(id: id, name: "Missing", kind: .command)
            },
            set: { formatters.update($0) }
        )
    }

    private func ruleBinding(for id: UUID) -> Binding<PreviewFileRule> {
        Binding(
            get: {
                preferences.previewFileRules.first(where: { $0.id == id })
                    ?? PreviewFileRule(id: id, pattern: "", treatment: .text, enabled: false)
            },
            set: { preferences.updatePreviewFileRule($0) }
        )
    }
}

// MARK: - Shared editors

private struct SyntaxPaletteEditor: View {
    @ObservedObject var preferences: AppPreferences
    @Environment(\.colorScheme) private var colorScheme
    @State private var editThemeID: String = ThemeCatalog.light.id

    private var baseTheme: AppTheme {
        editThemeID == ThemeCatalog.dark.id ? ThemeCatalog.dark : ThemeCatalog.light
    }

    private var editingPalette: SyntaxPalette {
        preferences.syntaxPalette(forThemeID: baseTheme.id, default: baseTheme.syntax)
    }

    private var hasOverride: Bool {
        preferences.syntaxPaletteOverrides[baseTheme.id] != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Edit palette for", selection: $editThemeID) {
                Text(ThemeCatalog.light.name).tag(ThemeCatalog.light.id)
                Text(ThemeCatalog.dark.name).tag(ThemeCatalog.dark.id)
            }
            .pickerStyle(.segmented)
            .onAppear {
                let resolved = ThemeCatalog.resolve(
                    mode: preferences.appearanceMode,
                    systemScheme: colorScheme
                )
                editThemeID = resolved.id
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], alignment: .leading, spacing: 8) {
                colorRow("Text", keyPath: \.text)
                colorRow("Keyword", keyPath: \.keyword)
                colorRow("String", keyPath: \.string)
                colorRow("Number", keyPath: \.number)
                colorRow("Comment", keyPath: \.comment)
                colorRow("Key", keyPath: \.key)
                colorRow("Tag", keyPath: \.tag)
                colorRow("Attribute", keyPath: \.attribute)
                colorRow("Punctuation", keyPath: \.punctuation)
            }

            HStack {
                if hasOverride {
                    Text("Customized")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Reset to defaults") {
                    preferences.resetSyntaxPalette(forThemeID: baseTheme.id)
                }
                .disabled(!hasOverride)
            }
        }
    }

    private func colorRow(_ title: String, keyPath: WritableKeyPath<SyntaxPalette, String>) -> some View {
        HStack(spacing: 8) {
            ColorPicker(
                title,
                selection: Binding(
                    get: {
                        Color(nsColor: SyntaxPalette.color(from: editingPalette[keyPath: keyPath]))
                    },
                    set: { newColor in
                        var next = editingPalette
                        next[keyPath: keyPath] = SyntaxPalette.hex(from: NSColor(newColor))
                        preferences.setSyntaxPalette(next, forThemeID: baseTheme.id)
                    }
                ),
                supportsOpacity: false
            )
            Text(editingPalette[keyPath: keyPath])
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
        }
    }
}

private struct FormatterEditorRow: View {
    @Binding var formatter: ContentFormatter
    var canMoveUp: Bool
    var canMoveDown: Bool
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void
    var onDelete: () -> Void

    @State private var patternsText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Name", text: $formatter.name)
                    .textFieldStyle(.roundedBorder)

                if formatter.isBuiltin {
                    Text("Built-in")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }

                Spacer(minLength: 0)

                Button(action: onMoveUp) {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.borderless)
                .disabled(!canMoveUp)

                Button(action: onMoveDown) {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.borderless)
                .disabled(!canMoveDown)

                if !formatter.isBuiltin {
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
            }

            if !formatter.isBuiltin {
                Picker("Engine", selection: $formatter.kind) {
                    ForEach(FormatterKind.allCases.filter { !$0.isBuiltinEngine || formatter.kind == $0 }) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
            } else {
                Text(formatter.kind.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if formatter.kind == .command {
                Text("Command")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $formatter.command)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 64, maxHeight: 120)
                    .border(Color.secondary.opacity(0.25))
            }

            Picker("Syntax coloring", selection: syntaxBinding) {
                Text("Auto").tag(Optional<SyntaxLanguage>.none)
                ForEach(SyntaxLanguage.allCases) { language in
                    Text(language.displayName).tag(Optional(language))
                }
            }

            Text("Match patterns (one regex per line)")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $patternsText)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 44, maxHeight: 80)
                .border(Color.secondary.opacity(0.25))
                .onChange(of: patternsText) { _, newValue in
                    let parsed = newValue
                        .split(whereSeparator: \.isNewline)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    if parsed != formatter.matchPatterns {
                        formatter.matchPatterns = parsed
                    }
                }
        }
        .padding(.vertical, 6)
        .onAppear {
            patternsText = formatter.matchPatterns.joined(separator: "\n")
        }
        .onChange(of: formatter.id) { _, _ in
            patternsText = formatter.matchPatterns.joined(separator: "\n")
        }
    }

    private var syntaxBinding: Binding<SyntaxLanguage?> {
        Binding(
            get: { formatter.syntax },
            set: { formatter.syntax = $0 }
        )
    }
}

private struct PreviewFileRuleRow: View {
    @Binding var rule: PreviewFileRule
    var formatters: [ContentFormatter]
    var canMoveUp: Bool
    var canMoveDown: Bool
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Toggle("Enabled", isOn: $rule.enabled)
                    .labelsHidden()
                    .help(rule.enabled ? "Rule enabled" : "Rule disabled")

                TextField("Regex pattern", text: $rule.pattern)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))

                Button(action: onMoveUp) {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.borderless)
                .disabled(!canMoveUp)

                Button(action: onMoveDown) {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.borderless)
                .disabled(!canMoveDown)

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }

            Picker("Treat as", selection: $rule.treatment) {
                ForEach(PreviewTreatment.allCases) { treatment in
                    Text(treatment.title).tag(treatment)
                }
            }

            if rule.treatment == .formatter {
                Picker("Formatter", selection: formatterIDBinding) {
                    Text("Select formatter").tag(Optional<UUID>.none)
                    ForEach(formatters) { formatter in
                        Text(formatter.name).tag(Optional(formatter.id))
                    }
                }
            }

            if rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Enter a regular expression.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if !rule.isValidPattern {
                Text("Invalid regular expression.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
    }

    private var formatterIDBinding: Binding<UUID?> {
        Binding(
            get: { rule.formatterID },
            set: { rule.formatterID = $0 }
        )
    }
}
