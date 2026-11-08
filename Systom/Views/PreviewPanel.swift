import AppKit
import SwiftUI

struct PreviewPanel: View {
    let url: URL?
    @Environment(\.appTheme) private var appTheme

    @State private var rawContent: String?
    @State private var displayContent: String?
    @State private var isMarkdown = false
    @State private var showRenderedMarkdown = true
    @State private var formatKind: PreviewFormatKind?
    @State private var errorText: String?
    @State private var isDirectory = false
    @State private var statusMessage: String?
    @State private var loadToken = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            toolbar
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onChange(of: url) { _, newValue in
            load(newValue)
        }
        .onAppear {
            load(url)
        }
    }

    private var title: String {
        guard let url else { return "Preview" }
        return url.lastPathComponent
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 8)

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if isMarkdown, rawContent != nil {
                Picker("Markdown", selection: $showRenderedMarkdown) {
                    Text("Rendered").tag(true)
                    Text("Raw").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 160)
                .labelsHidden()
                .help("Toggle rendered Markdown vs raw source")
            }

            if formatKind != nil, rawContent != nil {
                Button("Format") {
                    formatDisplay()
                }
                .help("Pretty-print this file")
            }

            if displayContent != nil || rawContent != nil {
                Button("Copy All") {
                    copyAll()
                }
                .help("Copy all preview text")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
    }

    @ViewBuilder
    private var content: some View {
        if url == nil {
            ContentUnavailableView(
                "No selection",
                systemImage: "doc.text.magnifyingglass",
                description: Text("Select a file to preview.")
            )
        } else if isDirectory {
            ContentUnavailableView(
                "Folder",
                systemImage: "folder",
                description: Text(url?.path ?? "")
            )
        } else if let errorText {
            ContentUnavailableView(
                "Can’t preview",
                systemImage: "exclamationmark.triangle",
                description: Text(errorText)
            )
        } else if let rawContent {
            if isMarkdown && showRenderedMarkdown {
                MarkdownWebView(markdown: rawContent, title: title, theme: appTheme)
            } else {
                PreviewTextView(
                    text: displayContent ?? rawContent,
                    isMonospaced: true,
                    attributed: nil
                )
            }
        } else {
            ProgressView("Loading…")
        }
    }

    private func formatDisplay() {
        guard let kind = formatKind, let source = displayContent ?? rawContent else { return }
        do {
            let formatted = try PreviewFormatting.format(source, as: kind)
            displayContent = formatted
            // Keep raw as original file bytes for "revert" feel on reload; display shows formatted.
            flashStatus("Formatted")
        } catch {
            flashStatus(error.localizedDescription)
        }
    }

    private func copyAll() {
        let text: String
        if isMarkdown && showRenderedMarkdown {
            text = rawContent ?? ""
        } else {
            text = displayContent ?? rawContent ?? ""
        }
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        flashStatus("Copied all")
    }

    private func flashStatus(_ message: String) {
        statusMessage = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if statusMessage == message {
                statusMessage = nil
            }
        }
    }

    private func load(_ url: URL?) {
        let token = UUID()
        loadToken = token
        rawContent = nil
        displayContent = nil
        errorText = nil
        isMarkdown = false
        formatKind = nil
        isDirectory = false
        statusMessage = nil
        showRenderedMarkdown = true

        guard let url else { return }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            errorText = "File not found."
            return
        }
        if isDir.boolValue {
            isDirectory = true
            return
        }

        guard Self.isPreviewableText(url) else {
            errorText = "No text preview for this file type."
            return
        }

        isMarkdown = Self.isMarkdown(url)
        formatKind = PreviewFormatKind.detect(from: url)

        Task.detached(priority: .userInitiated) {
            let result: Result<String, Error>
            do {
                let data = try Data(contentsOf: url, options: [.mappedIfSafe])
                let maxBytes = 1_500_000
                let slice = data.prefix(maxBytes)
                if let text = String(data: slice, encoding: .utf8)
                    ?? String(data: slice, encoding: .isoLatin1) {
                    var body = text
                    if data.count > maxBytes {
                        body += "\n\n… truncated preview …"
                    }
                    result = .success(body)
                } else {
                    result = .failure(
                        NSError(domain: "Systom", code: 1, userInfo: [
                            NSLocalizedDescriptionKey: "Not valid text."
                        ])
                    )
                }
            } catch {
                result = .failure(error)
            }

            await MainActor.run {
                guard loadToken == token else { return }
                switch result {
                case .success(let text):
                    rawContent = text
                    displayContent = text
                case .failure(let error):
                    errorText = error.localizedDescription
                }
            }
        }
    }

    static func isMarkdown(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "md" || ext == "markdown" || ext == "mdown" || ext == "mdx"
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
