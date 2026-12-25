import Foundation
#if canImport(SystomSyntax)
import SystomSyntax
#endif

/// How a matching file should be treated in the preview panel.
enum PreviewTreatment: String, CaseIterable, Identifiable, Codable {
    case text
    case markdown
    case formatter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: return "Text preview"
        case .markdown: return "Markdown"
        case .formatter: return "Formatter"
        }
    }
}

/// User-defined regex that enlists files for preview / formatting / colorization.
struct PreviewFileRule: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    /// NSRegularExpression pattern matched against the file name and full path.
    var pattern: String
    var treatment: PreviewTreatment
    /// Required when `treatment == .formatter`.
    var formatterID: UUID?
    var enabled: Bool

    init(
        id: UUID = UUID(),
        pattern: String,
        treatment: PreviewTreatment = .text,
        formatterID: UUID? = nil,
        enabled: Bool = true
    ) {
        self.id = id
        self.pattern = pattern
        self.treatment = treatment
        self.formatterID = formatterID
        self.enabled = enabled
    }

    var isValidPattern: Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return (try? NSRegularExpression(pattern: trimmed, options: [])) != nil
    }

    func matches(_ url: URL) -> Bool {
        guard enabled else { return false }
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let regex = try? NSRegularExpression(pattern: trimmed, options: []) else {
            return false
        }
        let candidates = [url.lastPathComponent, url.path]
        for candidate in candidates {
            let range = NSRange(candidate.startIndex..<candidate.endIndex, in: candidate)
            if regex.firstMatch(in: candidate, options: [], range: range) != nil {
                return true
            }
        }
        return false
    }

    // MARK: - Migration from enrollment-based rules

    private enum CodingKeys: String, CodingKey {
        case id, pattern, treatment, formatterID, enabled
        case enrollment // legacy
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        pattern = try container.decode(String.self, forKey: .pattern)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true

        if let treatment = try container.decodeIfPresent(PreviewTreatment.self, forKey: .treatment) {
            self.treatment = treatment
            formatterID = try container.decodeIfPresent(UUID.self, forKey: .formatterID)
        } else if let legacy = try container.decodeIfPresent(String.self, forKey: .enrollment) {
            switch legacy {
            case "markdown":
                treatment = .markdown
                formatterID = nil
            case "json":
                treatment = .formatter
                formatterID = ContentFormatter.jsonID
            case "yaml":
                treatment = .formatter
                formatterID = ContentFormatter.yamlID
            case "xml":
                treatment = .formatter
                formatterID = ContentFormatter.xmlID
            default:
                treatment = .text
                formatterID = nil
            }
        } else {
            treatment = .text
            formatterID = try container.decodeIfPresent(UUID.self, forKey: .formatterID)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(pattern, forKey: .pattern)
        try container.encode(treatment, forKey: .treatment)
        try container.encodeIfPresent(formatterID, forKey: .formatterID)
        try container.encode(enabled, forKey: .enabled)
    }
}

enum PreviewClassification {
    case unsupported
    case text
    case markdown
    case formatter(ContentFormatter)
    case image
    case pdf

    var isPreviewable: Bool {
        if case .unsupported = self { return false }
        return true
    }

    var isMarkdown: Bool {
        if case .markdown = self { return true }
        return false
    }

    var isImage: Bool {
        if case .image = self { return true }
        return false
    }

    var isPDF: Bool {
        if case .pdf = self { return true }
        return false
    }

    var isMedia: Bool { isImage || isPDF }

    var activeFormatter: ContentFormatter? {
        if case .formatter(let formatter) = self { return formatter }
        return nil
    }

    var syntax: SyntaxLanguage? {
        activeFormatter?.syntax
    }

    /// Resolution order: explicit rules → formatter matchPatterns → media → built-in text tables.
    static func classify(
        url: URL,
        rules: [PreviewFileRule],
        formatters: [ContentFormatter]
    ) -> PreviewClassification {
        let byID = Dictionary(uniqueKeysWithValues: formatters.map { ($0.id, $0) })

        if let rule = rules.first(where: { $0.matches(url) }) {
            switch rule.treatment {
            case .text:
                return .text
            case .markdown:
                return .markdown
            case .formatter:
                if let id = rule.formatterID, let formatter = byID[id] {
                    return .formatter(formatter)
                }
                return .text
            }
        }

        if let formatter = formatters.first(where: { $0.matches(url) }) {
            return .formatter(formatter)
        }

        if PreviewPanelBuiltins.isPDF(url) {
            return .pdf
        }
        if PreviewPanelBuiltins.isImage(url) {
            return .image
        }
        if PreviewPanelBuiltins.isMarkdown(url) {
            return .markdown
        }
        if let kind = PreviewFormatKind.detect(from: url) {
            return .formatter(ContentFormatter.builtin(for: kind))
        }
        if PreviewPanelBuiltins.isPreviewableText(url) {
            return .text
        }
        return .unsupported
    }
}

/// Built-in extension / name tables (fallback when no rule or formatter pattern matches).
enum PreviewPanelBuiltins {
    static func isMarkdown(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "md" || ext == "markdown" || ext == "mdown" || ext == "mdx"
    }

    static func isPDF(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf"
    }

    /// Raster/vector bitmaps. SVG stays on the XML/text path for source editing.
    static func isImage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        let imageExts: Set<String> = [
            "png", "jpg", "jpeg", "gif", "webp", "heic", "heif",
            "tif", "tiff", "bmp", "ico", "jp2", "j2k", "jpf",
        ]
        return imageExts.contains(ext)
    }

    static func isPreviewableText(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if isMarkdown(url) { return true }
        let textExts: Set<String> = [
            "txt", "text", "log", "csv", "tsv", "json", "jsonc", "yaml", "yml", "toml", "xml", "html", "htm",
            "css", "scss", "less", "js", "jsx", "ts", "tsx", "mjs", "cjs", "swift", "m", "mm", "h", "hpp", "c", "cc", "cpp",
            "py", "rb", "go", "rs", "java", "kt", "kts", "sh", "bash", "zsh", "fish", "ps1", "cmd", "bat",
            "sql", "graphql", "env", "ini", "cfg", "conf", "plist", "gitignore", "dockerignore", "editorconfig",
            "gradle", "properties", "rmd", "tex", "bib", "svg", "vue", "svelte", "php", "lua", "r", "pl",
            "makefile", "cmake", "dockerfile", "npmrc", "eslintrc", "prettierrc", "xhtml",
        ]
        if textExts.contains(ext) { return true }
        let name = url.lastPathComponent.lowercased()
        let named: Set<String> = [
            "makefile", "dockerfile", "jenkinsfile", "procfile", "gemfile", "rakefile", "podfile",
            "license", "licence", "readme", "changelog", "authors",
        ]
        if named.contains(name) { return true }
        return ext.isEmpty
    }
}
