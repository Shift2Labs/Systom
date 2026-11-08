import SwiftUI

@main
struct SystomApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 900, minHeight: 560)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1180, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Go") {
                Button("Enclosing Folder") {
                    NotificationCenter.default.post(name: .systomGoUp, object: nil)
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
            }
            CommandMenu("View") {
                Button("Toggle Hidden Files") {
                    NotificationCenter.default.post(name: .systomToggleHidden, object: nil)
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])
            }
        }
    }
}

extension Notification.Name {
    static let systomGoUp = Notification.Name("systom.goUp")
    static let systomToggleHidden = Notification.Name("systom.toggleHidden")
}
