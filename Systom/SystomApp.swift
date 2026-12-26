import AppKit
import SwiftUI

@main
struct SystomApp: App {
    @StateObject private var editCommands = EditCommandBridge.shared
    @StateObject private var preferences = AppPreferences.shared
    @StateObject private var updates = UpdateChecker.shared

    init() {
        // Prefer Finder-like tabs when the user opens additional windows.
        NSWindow.allowsAutomaticWindowTabbing = true
    }

    var body: some Scene {
        WindowGroup(id: Self.browserWindowID) {
            ThemeRoot(preferences: preferences) {
                ContentView()
                    .frame(minWidth: 900, minHeight: 560)
            }
            .onAppear {
                AppearanceApplier.apply(preferences.appearanceMode)
                updates.start()
                NSApp.keyWindow?.tabbingMode = .preferred
            }
            .alert(
                updates.availableUpdate.map { "Systom.IO \($0.version) is available" } ?? "Update available",
                isPresented: $updates.showUpdateAlert
            ) {
                Button("Download") { updates.openDownload() }
                Button("Remind Me Later", role: .cancel) { updates.remindLater() }
                Button("Skip This Version") { updates.skipAvailableUpdate() }
            } message: {
                Text(updateAlertMessage)
            }
            .alert("You’re up to date", isPresented: $updates.showUpToDateAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Systom.IO \(updates.currentVersion) is the latest release.")
            }
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1180, height: 720)
        .commands {
            WindowOpenCommands()

            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    updates.checkForUpdates(manual: true)
                }
            }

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

                Button("Add to Selection") {
                    NotificationCenter.default.post(name: .systomAddToSelection, object: nil)
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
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

                Button(preferences.showViewFilterBar ? "Hide View & Filter Bar" : "Show View & Filter Bar") {
                    NotificationCenter.default.post(name: .systomToggleViewFilterBar, object: nil)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("Filter Files…") {
                    NotificationCenter.default.post(name: .systomFocusFilter, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)

                Divider()

                Picker("View Mode", selection: $preferences.fileViewMode) {
                    ForEach(AppPreferences.FileViewMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Divider()

                // Zoom the active pane (Tree / List / Preview). Mutate preferences
                // directly so multi-window tabs don't each apply the step once.
                // "+" also matches ⌘= on US keyboards (same physical key).
                Button("Zoom In") {
                    ZoomActions.zoomIn()
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("Zoom Out") {
                    ZoomActions.zoomOut()
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("Actual Size") {
                    ZoomActions.resetCurrent()
                }
                .keyboardShortcut("0", modifiers: .command)

                Button("Reset All Zoom") {
                    ZoomActions.resetAll()
                }
                .keyboardShortcut("0", modifiers: [.command, .option])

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

    static let browserWindowID = "browser"

    private var updateAlertMessage: String {
        guard let release = updates.availableUpdate else {
            return "A newer Systom.IO release is available."
        }
        let current = updates.currentVersion
        var message = "You have \(current). Download the DMG and drag Systom.IO into Applications to update."
        if let notes = release.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            let trimmed = notes.count > 280 ? String(notes.prefix(280)) + "…" : notes
            message += "\n\n" + trimmed
        }
        return message
    }
}

/// File → New Tab / New Window. Each window owns its own `NavigationState` + selection.
private struct WindowOpenCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tab") {
                if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                    window.tabbingMode = .preferred
                    window.newWindowForTab(nil)
                } else {
                    openWindow(id: SystomApp.browserWindowID)
                }
            }
            .keyboardShortcut("t", modifiers: .command)

            Button("New Window") {
                openWindow(id: SystomApp.browserWindowID)
            }
            .keyboardShortcut("n", modifiers: .command)
        }
    }
}

extension Notification.Name {
    static let systomGoUp = Notification.Name("systom.goUp")
    static let systomGoBack = Notification.Name("systom.goBack")
    static let systomGoForward = Notification.Name("systom.goForward")
    static let systomToggleHidden = Notification.Name("systom.toggleHidden")
    static let systomTogglePreview = Notification.Name("systom.togglePreview")
    static let systomToggleViewFilterBar = Notification.Name("systom.toggleViewFilterBar")
    static let systomFocusFilter = Notification.Name("systom.focusFilter")
    static let systomOpenSettings = Notification.Name("systom.openSettings")
    static let systomSavePreview = Notification.Name("systom.savePreview")
    static let systomPreviewFileDidChangeOnDisk = Notification.Name("systom.previewFileDidChangeOnDisk")
    static let systomDuplicate = Notification.Name("systom.duplicate")
    static let systomGetInfo = Notification.Name("systom.getInfo")
    static let systomAddToSelection = Notification.Name("systom.addToSelection")
}
