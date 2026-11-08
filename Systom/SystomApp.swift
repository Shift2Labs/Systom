import SwiftUI

@main
struct SystomApp: App {
    @StateObject private var editCommands = EditCommandBridge.shared
    @StateObject private var preferences = AppPreferences.shared

    var body: some Scene {
        WindowGroup {
            ThemeRoot(preferences: preferences) {
                ContentView()
                    .frame(minWidth: 900, minHeight: 560)
            }
            .onAppear {
                AppearanceApplier.apply(preferences.appearanceMode)
            }
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1180, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandGroup(replacing: .pasteboard) {
                Button("Cut") { editCommands.cut() }
                    .keyboardShortcut("x", modifiers: .command)
                    .disabled(!editCommands.canCut)

                Button("Copy") { editCommands.copy() }
                    .keyboardShortcut("c", modifiers: .command)
                    .disabled(!editCommands.canCopy)

                Button("Paste") { editCommands.paste() }
                    .keyboardShortcut("v", modifiers: .command)
                    .disabled(!editCommands.canPaste)

                Button("Delete") { editCommands.delete() }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(!editCommands.canDelete)

                Divider()

                Button("Select All") { editCommands.selectAll() }
                    .keyboardShortcut("a", modifiers: .command)
                    .disabled(!editCommands.canSelectAll)
            }

            CommandMenu("Go") {
                Button("Enclosing Folder") {
                    NotificationCenter.default.post(name: .systomGoUp, object: nil)
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
            }

            // Merge into the system View menu — CommandMenu("View") would duplicate it.
            CommandGroup(after: .sidebar) {
                Button("Toggle Hidden Files") {
                    NotificationCenter.default.post(name: .systomToggleHidden, object: nil)
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Button("Toggle Preview Panel") {
                    NotificationCenter.default.post(name: .systomTogglePreview, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Divider()

                Picker("Appearance", selection: $preferences.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            }

            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    NotificationCenter.default.post(name: .systomOpenSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

extension Notification.Name {
    static let systomGoUp = Notification.Name("systom.goUp")
    static let systomToggleHidden = Notification.Name("systom.toggleHidden")
    static let systomTogglePreview = Notification.Name("systom.togglePreview")
    static let systomOpenSettings = Notification.Name("systom.openSettings")
}
