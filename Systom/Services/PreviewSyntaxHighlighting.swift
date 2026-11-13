import AppKit
import Foundation

/// Lightweight syntax coloring for structured preview languages (JSON / YAML / XML).
/// Palette comes from `AppTheme.syntax` so themes (and future custom skins) own the colors.
enum PreviewSyntaxHighlighting {
    /// Skip expensive highlighting above this size; preview still shows plain text.
    static let maxHighlightCharacters = 400_000

    static func highlight(
        _ text: String,
        as kind: PreviewFormatKind,
        theme: AppTheme,
        fontSize: CGFloat = 12
    ) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let base: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: theme.syntax.textColor,
        ]
        let storage = NSMutableAttributedString(string: text, attributes: base)
        recolor(storage, as: kind, theme: theme, fontSize: fontSize)
        return storage
    }

    /// Recolor existing storage in place (keeps undo stacks intact while editing).
    static func recolor(
        _ storage: NSMutableAttributedString,
        as kind: PreviewFormatKind,
        theme: AppTheme,
        fontSize: CGFloat = 12
    ) {
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let full = NSRange(location: 0, length: storage.length)
        guard full.length > 0 else { return }

        storage.addAttributes(
            [
                .font: font,
                .foregroundColor: theme.syntax.textColor,
            ],
            range: full
        )

        guard storage.string.count <= maxHighlightCharacters else { return }

        let palette = theme.syntax
        switch kind {
        case .json:
            colorJSON(in: storage, range: full, palette: palette)
        case .yaml:
            colorYAML(in: storage, range: full, palette: palette)
        case .xml:
            colorXML(in: storage, range: full, palette: palette)
        }
    }

    // MARK: - JSON / JSONC

    private static func colorJSON(
        in storage: NSMutableAttributedString,
        range: NSRange,
        palette: SyntaxPalette
    ) {
        // Structural tokens first; strings/comments re-applied last so they win.
        apply(regex: #"\b(true|false|null)\b"#, in: storage, range: range, color: palette.keywordColor)
        apply(regex: #"[{}\[\],:]"#, in: storage, range: range, color: palette.punctuationColor)
        apply(
            regex: #"(?<![\w.])[-+]?(?:\d+\.\d*|\.\d+|\d+)(?:[eE][-+]?\d+)?(?![\w.])"#,
            in: storage,
            range: range,
            color: palette.numberColor
        )
        apply(regex: #"//[^\n]*"#, in: storage, range: range, color: palette.commentColor)
        apply(regex: #"/\*[\s\S]*?\*/"#, in: storage, range: range, color: palette.commentColor)
        apply(regex: #""(?:\\.|[^"\\])*""#, in: storage, range: range, color: palette.stringColor)
        applyJSONKeys(in: storage, range: range, palette: palette)
    }

    private static func applyJSONKeys(
        in storage: NSMutableAttributedString,
        range: NSRange,
        palette: SyntaxPalette
    ) {
        apply(
            regex: #""(?:\\.|[^"\\])*"(?=\s*:)"#,
            in: storage,
            range: range,
            color: palette.keyColor
        )
    }

    // MARK: - YAML

    private static func colorYAML(
        in storage: NSMutableAttributedString,
        range: NSRange,
        palette: SyntaxPalette
    ) {
        apply(regex: #"\b(true|false|null|yes|no|on|off)\b"#, in: storage, range: range, color: palette.keywordColor)
        apply(
            regex: #"(?<![\w.])[-+]?(?:\d+\.\d*|\.\d+|\d+)(?:[eE][-+]?\d+)?(?![\w.])"#,
            in: storage,
            range: range,
            color: palette.numberColor
        )
        apply(regex: #"(?m)^\s*[^:#\n][^:\n]*?(?=\s*:)"#, in: storage, range: range, color: palette.keyColor)
        apply(regex: #"[&*][A-Za-z0-9_-]+"#, in: storage, range: range, color: palette.attributeColor)
        apply(regex: #"[{}\[\],:\-|?>]"#, in: storage, range: range, color: palette.punctuationColor)
        apply(regex: #"(?m)#.*$"#, in: storage, range: range, color: palette.commentColor)
        // Strings last so `#` / colons inside quotes keep string color.
        apply(regex: #""(?:\\.|[^"\\])*""#, in: storage, range: range, color: palette.stringColor)
        apply(regex: #"'(?:\\.|[^'\\])*'"#, in: storage, range: range, color: palette.stringColor)
    }

    // MARK: - XML / HTML / SVG / plist

    private static func colorXML(
        in storage: NSMutableAttributedString,
        range: NSRange,
        palette: SyntaxPalette
    ) {
        apply(regex: #"<!--[\s\S]*?-->"#, in: storage, range: range, color: palette.commentColor)
        apply(regex: #"<!\[CDATA\[[\s\S]*?\]\]>"#, in: storage, range: range, color: palette.stringColor)
        apply(regex: #"<\?[\s\S]*?\?>"#, in: storage, range: range, color: palette.punctuationColor)
        apply(regex: #"</?[A-Za-z_][\w:.-]*"#, in: storage, range: range, color: palette.tagColor)
        apply(regex: #"/?>"#, in: storage, range: range, color: palette.tagColor)
        apply(regex: #"\s([A-Za-z_][\w:.-]*)(?=\s*=)"#, in: storage, range: range, color: palette.attributeColor) {
            // Only color the attribute name capture, not the leading whitespace.
            $0.numberOfRanges > 1 ? $0.range(at: 1) : $0.range
        }
        apply(regex: #"=\s*("[^"]*"|'[^']*')"#, in: storage, range: range, color: palette.stringColor) {
            $0.numberOfRanges > 1 ? $0.range(at: 1) : $0.range
        }
        apply(regex: #"&[A-Za-z0-9#]+;"#, in: storage, range: range, color: palette.keywordColor)
    }

    // MARK: - Shared

    private static func apply(
        regex pattern: String,
        in storage: NSMutableAttributedString,
        range: NSRange,
        color: NSColor,
        rangeTransform: ((NSTextCheckingResult) -> NSRange)? = nil
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return }
        regex.enumerateMatches(in: storage.string, options: [], range: range) { match, _, _ in
            guard let match else { return }
            let target = rangeTransform?(match) ?? match.range
            guard target.location != NSNotFound, target.length > 0 else { return }
            storage.addAttribute(.foregroundColor, value: color, range: target)
        }
    }
}
