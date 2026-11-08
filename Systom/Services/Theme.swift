import AppKit
import SwiftUI

/// User-facing appearance preference: follow macOS, or force a theme.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// Semantic color tokens for Systom chrome and Markdown preview.
struct AppTheme: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let isDark: Bool

    // Hex colors used by HTML preview (and future custom surfaces).
    let background: String
    let foreground: String
    let muted: String
    let border: String
    let codeBackground: String
    let link: String
    let quote: String

    var colorScheme: ColorScheme { isDark ? .dark : .light }
}

enum ThemeCatalog {
    static let light = AppTheme(
        id: "light",
        name: "Light",
        isDark: false,
        background: "#ffffff",
        foreground: "#1d1d1f",
        muted: "#6e6e73",
        border: "#d2d2d7",
        codeBackground: "#f5f5f7",
        link: "#0066cc",
        quote: "#6e6e73"
    )

    static let dark = AppTheme(
        id: "dark",
        name: "Dark",
        isDark: true,
        background: "#1e1e1e",
        foreground: "#e8e8e8",
        muted: "#9a9a9a",
        border: "#3a3a3a",
        codeBackground: "#2a2a2a",
        link: "#6cb6ff",
        quote: "#8b949e"
    )

    static let all: [AppTheme] = [light, dark]

    static func theme(for id: String) -> AppTheme? {
        all.first { $0.id == id }
    }

    /// Resolve the concrete theme for a preference + effective color scheme.
    static func resolve(mode: AppearanceMode, systemScheme: ColorScheme) -> AppTheme {
        switch mode {
        case .light:
            return light
        case .dark:
            return dark
        case .system:
            return systemScheme == .dark ? dark : light
        }
    }
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue = ThemeCatalog.light
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

extension View {
    func appTheme(_ theme: AppTheme) -> some View {
        environment(\.appTheme, theme)
    }
}

@MainActor
enum AppearanceApplier {
    static func apply(_ mode: AppearanceMode) {
        NSApp.appearance = mode.nsAppearance
    }
}

/// Applies preferred color scheme, then injects the resolved `AppTheme` for descendants.
struct ThemeRoot<Content: View>: View {
    @ObservedObject var preferences: AppPreferences
    @ViewBuilder var content: () -> Content

    var body: some View {
        ThemeEnvironment(preferences: preferences, content: content)
            .preferredColorScheme(preferences.appearanceMode.colorScheme)
    }
}

private struct ThemeEnvironment<Content: View>: View {
    @ObservedObject var preferences: AppPreferences
    @Environment(\.colorScheme) private var colorScheme
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .appTheme(
                ThemeCatalog.resolve(
                    mode: preferences.appearanceMode,
                    systemScheme: colorScheme
                )
            )
    }
}
