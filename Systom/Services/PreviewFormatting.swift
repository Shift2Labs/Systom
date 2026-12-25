import Foundation

/// Built-in pretty-print engines (JSON / XML / YAML).
/// Syntax coloring for the preview panel uses `SyntaxLanguage` from SystomSyntax.
enum PreviewFormatKind: String, CaseIterable, Identifiable, Codable {
    case json
    case xml
    case yaml

    var id: String { rawValue }

    var title: String {
        switch self {
        case .json: return "JSON"
        case .xml: return "XML"
        case .yaml: return "YAML"
        }
    }

    static func detect(from url: URL) -> PreviewFormatKind? {
        switch url.pathExtension.lowercased() {
        case "json", "jsonc": return .json
        case "xml", "plist", "svg", "html", "htm", "xhtml": return .xml
        case "yaml", "yml": return .yaml
        default: return nil
        }
    }
}

enum PreviewFormatting {
    static func format(_ text: String, as kind: PreviewFormatKind) throws -> String {
        switch kind {
        case .json:
            return try formatJSON(text)
        case .xml:
            return try formatXML(text)
        case .yaml:
            return try formatYAML(text)
        }
    }

    private static func formatJSON(_ text: String) throws -> String {
        let data = Data(text.utf8)
        let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        let pretty = try JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys]
        )
        guard let string = String(data: pretty, encoding: .utf8) else {
            throw FormatError.invalidOutput
        }
        return string + "\n"
    }

    private static func formatXML(_ text: String) throws -> String {
        guard let data = text.data(using: .utf8) else { throw FormatError.invalidInput }
        let document = try XMLDocument(data: data, options: [.nodePreserveWhitespace, .nodePrettyPrint])
        // Re-parse with pretty print for consistent indentation.
        let pretty = document.xmlString(options: [.nodePrettyPrint])
        return pretty.hasSuffix("\n") ? pretty : pretty + "\n"
    }

    /// Best-effort YAML pretty print without an external parser:
    /// normalizes indentation to 2 spaces and cleans trailing whitespace.
    /// If content is valid JSON, formats as YAML-ish JSON pretty print instead.
    private static func formatYAML(_ text: String) throws -> String {
        if let data = text.data(using: .utf8),
           (try? JSONSerialization.jsonObject(with: data)) != nil {
            // JSON disguised as YAML — pretty-print as JSON (valid YAML subset).
            return try formatJSON(text)
        }

        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0) }

        var result: [String] = []
        for raw in lines {
            let trimmedRight = raw.replacingOccurrences(
                of: #"[ \t]+$"#,
                with: "",
                options: .regularExpression
            )
            if trimmedRight.trimmingCharacters(in: .whitespaces).isEmpty {
                result.append("")
                continue
            }
            // Convert leading tabs to spaces, then snap indent to multiples of 2.
            var line = trimmedRight.replacingOccurrences(of: "\t", with: "  ")
            if let match = line.range(of: #"^ +"#, options: .regularExpression) {
                let spaces = line.distance(from: match.lowerBound, to: match.upperBound)
                let normalized = (spaces / 2) * 2
                let body = line[match.upperBound...]
                line = String(repeating: " ", count: normalized) + body
            }
            result.append(line)
        }
        var joined = result.joined(separator: "\n")
        if !joined.hasSuffix("\n") { joined += "\n" }
        return joined
    }

    enum FormatError: LocalizedError {
        case invalidInput
        case invalidOutput

        var errorDescription: String? {
            switch self {
            case .invalidInput: return "Could not read text for formatting."
            case .invalidOutput: return "Formatting produced invalid output."
            }
        }
    }
}
