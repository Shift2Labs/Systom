import Foundation
#if canImport(SystomSyntax)
import SystomSyntax
#endif

/// How a formatter produces pretty-printed text.
enum FormatterKind: String, CaseIterable, Identifiable, Codable {
    case builtinJSON
    case builtinYAML
    case builtinXML
    /// Shell command: file contents on stdin → formatted text on stdout.
    case command

    var id: String { rawValue }

    var title: String {
        switch self {
        case .builtinJSON: return "Built-in JSON"
        case .builtinYAML: return "Built-in YAML"
        case .builtinXML: return "Built-in XML"
        case .command: return "Command (stdin → stdout)"
        }
    }

    var isBuiltinEngine: Bool {
        switch self {
        case .builtinJSON, .builtinYAML, .builtinXML: return true
        case .command: return false
        }
    }
}

/// First-class formatter: built-in pretty-printers or a user command/Node snippet.
struct ContentFormatter: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    var name: String
    var kind: FormatterKind
    /// Used when `kind == .command`. `{path}` / `{file}` substituted with the file path.
    var command: String
    /// Optional syntax coloring for this formatter.
    /// `nil` means Auto (detect from file name / content). Persisted raw values for
    /// `json` / `xml` / `yaml` stay backwards-compatible with older formatters.json.
    var syntax: SyntaxLanguage?
    /// Regexes matched against file name or full path. Associate this formatter to file types.
    var matchPatterns: [String]
    /// Built-in formatters are always present and cannot be deleted.
    var isBuiltin: Bool

    init(
        id: UUID = UUID(),
        name: String,
        kind: FormatterKind,
        command: String = "",
        syntax: SyntaxLanguage? = nil,
        matchPatterns: [String] = [],
        isBuiltin: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.command = command
        self.syntax = syntax
        self.matchPatterns = matchPatterns
        self.isBuiltin = isBuiltin
    }

    static let jsonID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    static let yamlID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    static let xmlID = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!

    static let builtins: [ContentFormatter] = [
        ContentFormatter(
            id: jsonID,
            name: "JSON",
            kind: .builtinJSON,
            syntax: .json,
            matchPatterns: [#"(?i)\.jsonc?$"#],
            isBuiltin: true
        ),
        ContentFormatter(
            id: yamlID,
            name: "YAML",
            kind: .builtinYAML,
            syntax: .yaml,
            matchPatterns: [#"(?i)\.ya?ml$"#],
            isBuiltin: true
        ),
        ContentFormatter(
            id: xmlID,
            name: "XML",
            kind: .builtinXML,
            syntax: .xml,
            matchPatterns: [#"(?i)\.(xml|plist|svg|html?|xhtml)$"#],
            isBuiltin: true
        ),
    ]

    /// Example custom formatter users can duplicate / start from.
    static func makeNodeJSONExample() -> ContentFormatter {
        ContentFormatter(
            name: "Node JSON",
            kind: .command,
            // swiftlint:disable:next line_length
            command: #"node -e 'let s="";process.stdin.setEncoding("utf8");process.stdin.on("data",d=>s+=d);process.stdin.on("end",()=>{try{process.stdout.write(JSON.stringify(JSON.parse(s),null,2)+"\n")}catch(e){console.error(String(e));process.exit(1)}})'"#,
            syntax: .json,
            matchPatterns: [#"(?i)\.json5$"#],
            isBuiltin: false
        )
    }

    func matches(_ url: URL) -> Bool {
        let candidates = [url.lastPathComponent, url.path]
        for pattern in matchPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { continue }
            for candidate in candidates {
                let range = NSRange(candidate.startIndex..<candidate.endIndex, in: candidate)
                if regex.firstMatch(in: candidate, options: [], range: range) != nil {
                    return true
                }
            }
        }
        return false
    }

    func resolvedCommand(for path: String) -> String {
        command
            .replacingOccurrences(of: "{path}", with: path)
            .replacingOccurrences(of: "{file}", with: path)
    }

    static func builtin(for syntax: PreviewFormatKind) -> ContentFormatter {
        switch syntax {
        case .json: return builtins[0]
        case .yaml: return builtins[1]
        case .xml: return builtins[2]
        }
    }
}
