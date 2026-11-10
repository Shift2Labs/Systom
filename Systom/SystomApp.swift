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

            CommandGroup(after: .newItem) {
                Button("Save") {
                    NotificationCenter.default.post(name: .systomSavePreview, object: nil)
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("Duplicate") {
                    NotificationCenter.default.post(name: .systomDuplicate, object: nil)
                }
                .keyboardShortcut("d", modifiers: .command)

                Button("Get Info") {
                    NotificationCenter.default.post(name: .systomGetInfo, object: nil)
                }
                .keyboardShortcut("i", modifiers: .command)
            }

            CommandGroup(replacing: .undoRedo) {
                Button(editCommands.undoMenuTitle) { editCommands.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!editCommands.canUndo)

                Button(editCommands.redoMenuTitle) { editCommands.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!editCommands.canRedo)
            }

            CommandGroup(replacing: .pasteboard) {
                // Keep Cut/Copy/Paste/Select All enabled so ⌘C/⌘V reach text fields and
                // the preview even when no files are selected. Actions decide file vs text.
                Button("Cut") { editCommands.cut() }
                    .keyboardShortcut("x", modifiers: .command)

                Button("Copy") { editCommands.copy() }
                    .keyboardShortcut("c", modifiers: .command)

                Button("Paste") { editCommands.paste() }
                    .keyboardShortcut("v", modifiers: .command)

                Button("Delete") { editCommands.delete() }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(!editCommands.canDelete)

                Divider()

                Button("Select All") { editCommands.selectAll() }
                    .keyboardShortcut("a", modifiers: .command)
            }

            CommandMenu("Go") {
                Button("Back") {
                    NotificationCenter.default.post(name: .systomGoBack, object: nil)
                }
                .keyboardShortcut("[", modifiers: .command)

                Button("Forward") {
                    NotificationCenter.default.post(name: .systomGoForward, object: nil)
                }
                .keyboardShortcut("]", modifiers: .command)

                Divider()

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
    static let systomGoBack = Notification.Name("systom.goBack")
    static let systomGoForward = Notification.Name("systom.goForward")
    static let systomToggleHidden = Notification.Name("systom.toggleHidden")
    static let systomTogglePreview = Notification.Name("systom.togglePreview")
    static let systomOpenSettings = Notification.Name("systom.openSettings")
    static let systomSavePreview = Notification.Name("systom.savePreview")
    static let systomPreviewFileDidChangeOnDisk = Notification.Name("systom.previewFileDidChangeOnDisk")
    static let systomDuplicate = Notification.Name("systom.duplicate")
    static let systomGetInfo = Notification.Name("systom.getInfo")
}
