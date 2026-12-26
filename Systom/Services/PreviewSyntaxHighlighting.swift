import AppKit
import Foundation
#if canImport(SystomSyntax)
import SystomSyntax
#endif

/// Preview-panel syntax coloring backed by SystomSyntax.
/// Palette comes from `AppTheme.syntax` so themes (and custom skins) own the colors.
enum PreviewSyntaxHighlighting {
    /// Skip expensive highlighting above this size; preview still shows plain text.
    static let maxHighlightCharacters = 400_000

    /// Resolve an explicit formatter preference, otherwise detect from name + content.
    static func resolveLanguage(
        preference: SyntaxLanguage?,
        fileName: String?,
        content: String
    ) -> SyntaxLanguage {
        if let preference {
            return preference
        }
        return SyntaxLanguage.detect(fileName: fileName, content: content)
    }

    static func highlight(
        _ text: String,
        language: SyntaxLanguage,
        theme: AppTheme,
        fontSize: CGFloat = 12
    ) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        return SyntaxHighlighter.highlight(
            text,
            language: language,
            font: font,
            theme: makeTheme(from: theme.syntax),
            maxLength: maxHighlightCharacters
        )
    }

    /// Recolor existing storage in place (keeps undo stacks intact while editing).
    static func recolor(
        _ storage: NSTextStorage,
        language: SyntaxLanguage,
        theme: AppTheme,
        fontSize: CGFloat = 12
    ) {
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        SyntaxHighlighter.apply(
            storage,
            language: language,
            font: font,
            theme: makeTheme(from: theme.syntax),
            maxLength: maxHighlightCharacters
        )
    }

    // MARK: - Theme bridge

    /// Map Systom's persisted `SyntaxPalette` onto SystomSyntax's semantic `SyntaxTheme`.
    private static func makeTheme(from palette: SyntaxPalette) -> SyntaxTheme {
        SyntaxTheme(
            keyword: palette.keywordColor,
            type: palette.attributeColor,
            string: palette.stringColor,
            number: palette.numberColor,
            comment: palette.commentColor,
            property: palette.keyColor,
            tag: palette.tagColor,
            variable: palette.attributeColor,
            boolean: palette.keywordColor,
            operator: palette.punctuationColor,
            punctuation: palette.punctuationColor,
            plain: palette.textColor
        )
    }
}
