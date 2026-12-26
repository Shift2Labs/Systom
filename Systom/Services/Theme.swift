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

/// Syntax colors for structured-file preview highlighting.
/// Hex strings keep themes serializable / user-customizable.
struct SyntaxPalette: Equatable, Hashable, Codable {
    var text: String
    var keyword: String
    var string: String
    var number: String
    var comment: String
    var punctuation: String
    var key: String
    var tag: String
    var attribute: String

    func nsColor(_ hex: String) -> NSColor {
        Self.color(from: hex)
    }

    var textColor: NSColor { nsColor(text) }
    var keywordColor: NSColor { nsColor(keyword) }
    var stringColor: NSColor { nsColor(string) }
    var numberColor: NSColor { nsColor(number) }
    var commentColor: NSColor { nsColor(comment) }
    var punctuationColor: NSColor { nsColor(punctuation) }
    var keyColor: NSColor { nsColor(key) }
    var tagColor: NSColor { nsColor(tag) }
    var attributeColor: NSColor { nsColor(attribute) }

    /// Stable token used to invalidate preview attributed strings when colors change.
    var revisionToken: String {
        [text, keyword, string, number, comment, punctuation, key, tag, attribute].joined(separator: "|")
    }

    static func color(from hex: String) -> NSColor {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let int = UInt32(value, radix: 16) else {
            return .labelColor
        }
        let r = CGFloat((int >> 16) & 0xFF) / 255
        let g = CGFloat((int >> 8) & 0xFF) / 255
        let b = CGFloat(int & 0xFF) / 255
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    static func hex(from color: NSColor) -> String {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        rgb.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(
            format: "#%02X%02X%02X",
            Int((r * 255).rounded()),
            Int((g * 255).rounded()),
            Int((b * 255).rounded())
        )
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
    var syntax: SyntaxPalette

    var colorScheme: ColorScheme { isDark ? .dark : .light }

    func withSyntax(_ palette: SyntaxPalette) -> AppTheme {
        var copy = self
        copy.syntax = palette
        return copy
    }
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
        quote: "#6e6e73",
        syntax: SyntaxPalette(
            text: "#1d1d1f",
            keyword: "#9b2393",
            string: "#c41a16",
            number: "#1c00cf",
            comment: "#5d6c79",
            punctuation: "#6e6e73",
            key: "#0b4f79",
            tag: "#02638c",
            attribute: "#815f03"
        )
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
        quote: "#8b949e",
        syntax: SyntaxPalette(
            text: "#e8e8e8",
            keyword: "#ff7ab2",
            string: "#fc6a5d",
            number: "#d0bf69",
            comment: "#7f8c98",
            punctuation: "#a9b1bc",
            key: "#67b7a4",
            tag: "#5dd8ff",
            attribute: "#d0a8ff"
        )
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

    static func resolve(
        mode: AppearanceMode,
        systemScheme: ColorScheme,
        syntaxOverrides: [String: SyntaxPalette]
    ) -> AppTheme {
        let base = resolve(mode: mode, systemScheme: systemScheme)
        if let override = syntaxOverrides[base.id] {
            return base.withSyntax(override)
        }
        return base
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
        // `NSApp` is nil in command-line test processes; creating the shared app is safe.
        NSApplication.shared.appearance = mode.nsAppearance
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
                    systemScheme: colorScheme,
                    syntaxOverrides: preferences.syntaxPaletteOverrides
                )
            )
    }
}
