import Foundation

/// Small Markdown → HTML converter for preview (common README constructs).
enum MarkdownHTML {
    static func convert(_ markdown: String) -> String {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        var html: [String] = []
        var i = 0
        var inCodeBlock = false
        var codeLanguage = ""
        var codeLines: [String] = []
        var paragraph: [String] = []
        var listKind: ListKind?
        var listItems: [String] = []

        enum ListKind { case ul, ol }

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            let joined = paragraph.joined(separator: " ")
            html.append("<p>\(inline(joined))</p>")
            paragraph.removeAll()
        }

        func flushList() {
            guard let kind = listKind, !listItems.isEmpty else { return }
            let tag = kind == .ul ? "ul" : "ol"
            html.append("<\(tag)>")
            for item in listItems {
                html.append("<li>\(inline(item))</li>")
            }
            html.append("</\(tag)>")
            listItems.removeAll()
            listKind = nil
        }

        func flushCode() {
            let body = escape(codeLines.joined(separator: "\n"))
            let cls = codeLanguage.isEmpty ? "" : " class=\"language-\(escape(codeLanguage))\""
            html.append("<pre><code\(cls)>\(body)\n</code></pre>")
            codeLines.removeAll()
            codeLanguage = ""
            inCodeBlock = false
        }

        while i < lines.count {
            let line = lines[i]

            if line.hasPrefix("```") {
                flushParagraph()
                flushList()
                if inCodeBlock {
                    flushCode()
                } else {
                    inCodeBlock = true
                    codeLanguage = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                i += 1
                continue
            }

            if inCodeBlock {
                codeLines.append(line)
                i += 1
                continue
            }

            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flushParagraph()
                flushList()
                i += 1
                continue
            }

            if trimmed.hasPrefix("---") || trimmed.hasPrefix("***") || trimmed.hasPrefix("___"),
               trimmed.filter({ $0 == "-" || $0 == "*" || $0 == "_" }).count == trimmed.count,
               trimmed.count >= 3 {
                flushParagraph()
                flushList()
                html.append("<hr>")
                i += 1
                continue
            }

            if let heading = matchHeading(trimmed) {
                flushParagraph()
                flushList()
                html.append("<h\(heading.level)>\(inline(heading.text))</h\(heading.level)>")
                i += 1
                continue
            }

            if let quote = matchBlockquote(trimmed) {
                flushParagraph()
                flushList()
                html.append("<blockquote><p>\(inline(quote))</p></blockquote>")
                i += 1
                continue
            }

            if let item = matchUnordered(trimmed) {
                flushParagraph()
                if listKind != .ul {
                    flushList()
                    listKind = .ul
                }
                listItems.append(item)
                i += 1
                continue
            }

            if let item = matchOrdered(trimmed) {
                flushParagraph()
                if listKind != .ol {
                    flushList()
                    listKind = .ol
                }
                listItems.append(item)
                i += 1
                continue
            }

            flushList()
            paragraph.append(trimmed)
            i += 1
        }

        if inCodeBlock { flushCode() }
        flushParagraph()
        flushList()

        return html.joined(separator: "\n")
    }

    static func document(bodyHTML: String, title: String, theme: AppTheme = ThemeCatalog.dark) -> String {
        let scheme = theme.isDark ? "dark" : "light"
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escape(title))</title>
        <style>
          :root {
            color-scheme: \(scheme);
            --bg: \(theme.background);
            --fg: \(theme.foreground);
            --muted: \(theme.muted);
            --border: \(theme.border);
            --code-bg: \(theme.codeBackground);
            --link: \(theme.link);
            --quote: \(theme.quote);
          }
          html, body {
            margin: 0;
            padding: 0;
            background: var(--bg);
            color: var(--fg);
            font: 14px/1.55 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
          }
          .markdown-body {
            padding: 16px 18px 28px;
            max-width: 52rem;
          }
          h1, h2, h3, h4, h5, h6 {
            line-height: 1.25;
            margin: 1.4em 0 0.6em;
            font-weight: 650;
          }
          h1 { font-size: 1.75em; border-bottom: 1px solid var(--border); padding-bottom: 0.3em; }
          h2 { font-size: 1.4em; border-bottom: 1px solid var(--border); padding-bottom: 0.25em; }
          h3 { font-size: 1.2em; }
          p { margin: 0 0 1em; }
          a { color: var(--link); text-decoration: none; }
          a:hover { text-decoration: underline; }
          ul, ol { margin: 0 0 1em; padding-left: 1.6em; }
          li { margin: 0.25em 0; }
          hr {
            border: none;
            border-top: 1px solid var(--border);
            margin: 1.5em 0;
          }
          blockquote {
            margin: 0 0 1em;
            padding: 0.2em 0 0.2em 1em;
            border-left: 3px solid var(--border);
            color: var(--quote);
          }
          code {
            font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
            font-size: 0.9em;
            background: var(--code-bg);
            padding: 0.15em 0.4em;
            border-radius: 4px;
          }
          pre {
            background: var(--code-bg);
            border: 1px solid var(--border);
            border-radius: 8px;
            padding: 12px 14px;
            overflow: auto;
            margin: 0 0 1em;
          }
          pre code {
            background: transparent;
            padding: 0;
            font-size: 12px;
            line-height: 1.45;
          }
          img { max-width: 100%; }
          table {
            border-collapse: collapse;
            margin-bottom: 1em;
            width: 100%;
          }
          th, td {
            border: 1px solid var(--border);
            padding: 6px 10px;
            text-align: left;
          }
        </style>
        </head>
        <body>
          <article class="markdown-body">
        \(bodyHTML)
          </article>
        </body>
        </html>
        """
    }

    private static func matchHeading(_ line: String) -> (level: Int, text: String)? {
        guard line.hasPrefix("#") else { return nil }
        var level = 0
        for ch in line {
            if ch == "#" { level += 1 } else { break }
        }
        guard level >= 1, level <= 6 else { return nil }
        let idx = line.index(line.startIndex, offsetBy: level)
        guard idx < line.endIndex, line[idx] == " " || line[idx] == "\t" else { return nil }
        let text = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
        return (level, text)
    }

    private static func matchBlockquote(_ line: String) -> String? {
        if line.hasPrefix("> ") { return String(line.dropFirst(2)) }
        if line == ">" { return "" }
        return nil
    }

    private static func matchUnordered(_ line: String) -> String? {
        for prefix in ["- ", "* ", "+ "] {
            if line.hasPrefix(prefix) { return String(line.dropFirst(prefix.count)) }
        }
        return nil
    }

    private static func matchOrdered(_ line: String) -> String? {
        // e.g. 1. item
        guard let dot = line.firstIndex(of: ".") else { return nil }
        let number = line[line.startIndex..<dot]
        guard !number.isEmpty, number.allSatisfy(\.isNumber) else { return nil }
        let after = line.index(after: dot)
        guard after < line.endIndex, line[after] == " " else { return nil }
        return String(line[line.index(after: after)...])
    }

    private static func inline(_ text: String) -> String {
        inlineFromRaw(text)
    }

    private static func inlineFromRaw(_ text: String) -> String {
        var result = ""
        var i = text.startIndex

        while i < text.endIndex {
            // Inline code
            if text[i] == "`" {
                if let end = text[text.index(after: i)..<text.endIndex].firstIndex(of: "`") {
                    let code = text[text.index(after: i)..<end]
                    result += "<code>\(escape(String(code)))</code>"
                    i = text.index(after: end)
                    continue
                }
            }

            // Links [label](url)
            if text[i] == "[" {
                if let labelEnd = text[i..<text.endIndex].firstIndex(of: "]"),
                   labelEnd < text.endIndex,
                   text.index(after: labelEnd) < text.endIndex,
                   text[text.index(after: labelEnd)] == "(",
                   let urlEnd = text[text.index(labelEnd, offsetBy: 2)..<text.endIndex].firstIndex(of: ")") {
                    let label = text[text.index(after: i)..<labelEnd]
                    let urlStart = text.index(labelEnd, offsetBy: 2)
                    let url = text[urlStart..<urlEnd]
                    result += "<a href=\"\(escape(String(url)))\">\(escape(String(label)))</a>"
                    i = text.index(after: urlEnd)
                    continue
                }
            }

            // Bold **text** or __text__
            if matches(text, at: i, "**") || matches(text, at: i, "__") {
                let marker = matches(text, at: i, "**") ? "**" : "__"
                let start = text.index(i, offsetBy: 2)
                if let end = findClosing(text, from: start, marker: marker) {
                    let inner = text[start..<end]
                    result += "<strong>\(inlineFromRaw(String(inner)))</strong>"
                    i = text.index(end, offsetBy: 2)
                    continue
                }
            }

            // Italic *text* or _text_
            if text[i] == "*" || text[i] == "_" {
                let start = text.index(after: i)
                if start < text.endIndex,
                   let end = text[start..<text.endIndex].firstIndex(of: text[i]),
                   end != start {
                    let inner = text[start..<end]
                    result += "<em>\(inlineFromRaw(String(inner)))</em>"
                    i = text.index(after: end)
                    continue
                }
            }

            result += escape(String(text[i]))
            i = text.index(after: i)
        }

        return result
    }

    private static func matches(_ text: String, at i: String.Index, _ marker: String) -> Bool {
        guard let end = text.index(i, offsetBy: marker.count, limitedBy: text.endIndex) else { return false }
        return text[i..<end] == marker
    }

    private static func findClosing(_ text: String, from start: String.Index, marker: String) -> String.Index? {
        var i = start
        while i < text.endIndex {
            if matches(text, at: i, marker) { return i }
            i = text.index(after: i)
        }
        return nil
    }

    private static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
