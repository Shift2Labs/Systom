import AppKit
import Foundation
#if canImport(SystomSyntax)
import SystomSyntax
#endif

/// SystomSyntax integration: language detection, formatter decode compat, multi-language highlight.
extension SystomLogicTests {
    static func testFormatterSyntaxKindDecodeCompatibility() {
        // Legacy formatters.json used PreviewFormatKind raw values for `syntax`.
        // Those same strings must decode as SyntaxLanguage without wiping settings.
        let legacyJSON = """
        [
          {
            "id": "00000000-0000-4000-8000-000000000001",
            "name": "JSON",
            "kind": "builtinJSON",
            "command": "",
            "syntax": "json",
            "matchPatterns": ["(?i)\\\\.jsonc?$"],
            "isBuiltin": true
          },
          {
            "id": "00000000-0000-4000-8000-000000000002",
            "name": "YAML",
            "kind": "builtinYAML",
            "command": "",
            "syntax": "yaml",
            "matchPatterns": ["(?i)\\\\.ya?ml$"],
            "isBuiltin": true
          },
          {
            "id": "00000000-0000-4000-8000-000000000003",
            "name": "XML",
            "kind": "builtinXML",
            "command": "",
            "syntax": "xml",
            "matchPatterns": ["(?i)\\\\.(xml|plist|svg|html?|xhtml)$"],
            "isBuiltin": true
          },
          {
            "id": "11111111-1111-4111-8111-111111111111",
            "name": "Custom Auto",
            "kind": "command",
            "command": "cat",
            "matchPatterns": [],
            "isBuiltin": false
          },
          {
            "id": "22222222-2222-4222-8222-222222222222",
            "name": "Custom Swift",
            "kind": "command",
            "command": "cat",
            "syntax": "swift",
            "matchPatterns": ["(?i)\\\\.swift$"],
            "isBuiltin": false
          }
        ]
        """
        do {
            let decoded = try JSONDecoder().decode(
                [ContentFormatter].self,
                from: Data(legacyJSON.utf8)
            )
            expect(decoded.count == 5, "decoded five formatters")
            expect(decoded[0].syntax == .json, "legacy json syntax decodes")
            expect(decoded[1].syntax == .yaml, "legacy yaml syntax decodes")
            expect(decoded[2].syntax == .xml, "legacy xml syntax decodes")
            expect(decoded[3].syntax == nil, "missing syntax means Auto (nil)")
            expect(decoded[4].syntax == .swift, "new language raw value decodes")

            let reencoded = try JSONEncoder().encode(decoded[0])
            let roundTrip = try JSONDecoder().decode(ContentFormatter.self, from: reencoded)
            expect(roundTrip.syntax == .json, "json syntax survives encode/decode")
        } catch {
            failures += 1
            fputs("FAIL: formatter syntax decode \(error)\n", stderr)
        }
    }

    static func testSystomSyntaxLanguageDetection() {
        expect(SyntaxLanguage.detect(fileName: "main.swift") == .swift, "swift by extension")
        expect(SyntaxLanguage.detect(fileName: "app.ts") == .typescript, "typescript by extension")
        expect(SyntaxLanguage.detect(fileName: "script.py") == .python, "python by extension")
        expect(SyntaxLanguage.detect(fileName: "Dockerfile") == .dockerfile, "Dockerfile by name")
        expect(SyntaxLanguage.detect(fileName: ".env") == .ini, ".env by name")
        expect(SyntaxLanguage.detect(fileName: "main.tf") == .hcl, "terraform by extension")
        expect(SyntaxLanguage.detect(fileName: "style.css") == .css, "css by extension")
        expect(SyntaxLanguage.detect(fileName: "query.sql") == .sql, "sql by extension")
        expect(SyntaxLanguage.detect(fileName: "Cargo.toml") == .toml, "toml by name/ext")

        expect(SyntaxLanguage.detect(content: "SELECT 1 FROM dual") == .sql, "sql by content")
        expect(
            SyntaxLanguage.detect(content: #"node -e 'console.log(1)'"#) == .shell,
            "shell one-liner by content"
        )
        expect(
            SyntaxLanguage.detect(fileName: nil, content: "hello") == .plainText,
            "unknown content falls back to plainText"
        )

        let resolvedAuto = PreviewSyntaxHighlighting.resolveLanguage(
            preference: nil,
            fileName: "lib.rs",
            content: "fn main() {}"
        )
        expect(resolvedAuto == .rust, "Auto resolves rust from filename")

        let resolvedForced = PreviewSyntaxHighlighting.resolveLanguage(
            preference: .plainText,
            fileName: "lib.rs",
            content: "fn main() {}"
        )
        expect(resolvedForced == .plainText, "explicit Plain Text wins over detection")

        expect(SyntaxLanguage.allCases.count >= 19, "built-in language coverage (~19+)")
    }

    static func testSystomSyntaxMultiLanguageHighlighting() {
        let theme = ThemeCatalog.light
        let samples: [(SyntaxLanguage, String)] = [
            (.javascript, "const answer = 42; // done"),
            (.typescript, "const x: number = 1;"),
            (.swift, "let value = true // ok"),
            (.python, "def hello():\n    return 1  # hi"),
            (.shell, "echo hello # comment"),
            (.sql, "SELECT id FROM users WHERE active = 1;"),
            (.go, "package main\nfunc main() {}"),
            (.rust, "fn main() { let x = 1; }"),
            (.cFamily, "int main(void) { return 0; }"),
            (.css, "body { color: red; }"),
            (.hcl, "resource \"aws_s3_bucket\" \"b\" {}"),
            (.dockerfile, "FROM alpine\nRUN echo hi"),
            (.toml, "[package]\nname = \"demo\""),
            (.ini, "[section]\nkey=value"),
            (.markdown, "# Title\n\nHello **world**"),
            (.json, #"{"a": 1}"#),
            (.yaml, "a: 1\nb: true"),
            (.xml, #"<root attr="x"/>"#),
        ]

        for (language, source) in samples {
            let highlighted = PreviewSyntaxHighlighting.highlight(
                source,
                language: language,
                theme: theme
            )
            expect(
                highlighted.length == (source as NSString).length,
                "\(language.rawValue) highlight length matches source"
            )
            expect(highlighted.length > 0, "\(language.rawValue) highlight non-empty")
        }

        // Shell one-liner path also tokenizes embedded language bodies.
        let oneLiner = #"node -e 'const x = 1;'"#
        expect(ShellOneLiner.parse(oneLiner)?.embeddedLanguage == .javascript, "node -e embeds JS")
        let shellHighlight = PreviewSyntaxHighlighting.highlight(
            oneLiner,
            language: .shell,
            theme: theme
        )
        expect(shellHighlight.length > 0, "shell one-liner highlights")
    }
}
