import AppKit
import PDFKit
import SwiftUI

struct PreviewPanel: View {
    let url: URL?
    @Environment(\.appTheme) private var appTheme
    @ObservedObject private var preferences = AppPreferences.shared
    @ObservedObject private var formatters = FormatterStore.shared

    @State private var rawContent: String?
    @State private var displayContent: String?
    @State private var isMarkdown = false
    @State private var showRenderedMarkdown = true
    @State private var activeFormatter: ContentFormatter?
    @State private var mediaKind: MediaKind?
    @State private var mediaInfo: String?
    @State private var isFormatting = false
    @State private var errorText: String?
    @State private var isDirectory = false
    @State private var statusMessage: String?
    @State private var loadToken = UUID()

    private enum MediaKind {
        case image
        case pdf
    }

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
        .onChange(of: preferences.previewFileRules) { _, _ in
            load(url)
        }
        .onChange(of: formatters.formatters) { _, _ in
            load(url)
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

            if let mediaInfo {
                Text(mediaInfo)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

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

            if activeFormatter != nil, rawContent != nil, mediaKind == nil {
                Button {
                    formatDisplay()
                } label: {
                    if isFormatting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Format")
                    }
                }
                .disabled(isFormatting)
                .help(activeFormatter.map { "Format with \($0.name)" } ?? "Format")
            }

            if mediaKind == nil, displayContent != nil || rawContent != nil {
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
        } else if let url, mediaKind == .image {
            PreviewImageView(url: url)
        } else if let url, mediaKind == .pdf {
            PreviewPDFView(url: url)
        } else if let rawContent {
            if isMarkdown && showRenderedMarkdown {
                MarkdownWebView(markdown: rawContent, title: title, theme: appTheme)
            } else {
                let plain = displayContent ?? rawContent
                PreviewTextView(
                    text: plain,
                    isMonospaced: true,
                    attributed: highlightedContent(for: plain),
                    revision: "\(appTheme.id)-\(activeFormatter?.id.uuidString ?? "plain")-\(activeFormatter?.syntax?.rawValue ?? "none")"
                )
            }
        } else {
            ProgressView("Loading…")
        }
    }

    private func highlightedContent(for text: String) -> NSAttributedString? {
        guard let syntax = activeFormatter?.syntax else { return nil }
        return PreviewSyntaxHighlighting.highlight(text, as: syntax, theme: appTheme)
    }

    private func formatDisplay() {
        guard let formatter = activeFormatter,
              let source = displayContent ?? rawContent,
              !isFormatting else { return }
        isFormatting = true
        flashStatus("Formatting…")
        let fileURL = url
        Task { @MainActor in
            defer { isFormatting = false }
            do {
                let formatted = try await FormatterRunner.format(
                    source,
                    using: formatter,
                    fileURL: fileURL
                )
                displayContent = formatted
                flashStatus("Formatted · \(formatter.name)")
            } catch {
                flashStatus(error.localizedDescription)
            }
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
        activeFormatter = nil
        mediaKind = nil
        mediaInfo = nil
        isFormatting = false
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

        let classification = PreviewClassification.classify(
            url: url,
            rules: preferences.previewFileRules,
            formatters: formatters.formatters
        )
        guard classification.isPreviewable else {
            errorText = "No text preview for this file type."
            return
        }

        isMarkdown = classification.isMarkdown
        activeFormatter = classification.activeFormatter

        if classification.isImage {
            mediaKind = .image
            Task.detached(priority: .userInitiated) {
                let info = Self.imageInfo(for: url)
                await MainActor.run {
                    guard loadToken == token else { return }
                    if let info {
                        mediaInfo = info
                    } else {
                        errorText = "Couldn’t load image."
                        mediaKind = nil
                    }
                }
            }
            return
        }

        if classification.isPDF {
            mediaKind = .pdf
            Task.detached(priority: .userInitiated) {
                let info = Self.pdfInfo(for: url)
                await MainActor.run {
                    guard loadToken == token else { return }
                    if let info {
                        mediaInfo = info
                    } else {
                        errorText = "Couldn’t load PDF."
                        mediaKind = nil
                    }
                }
            }
            return
        }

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

    nonisolated private static func imageInfo(for url: URL) -> String? {
        guard let image = NSImage(contentsOf: url) else { return nil }
        // Report pixel dimensions; image.size is in points and depends on embedded DPI.
        let rep = image.representations.max { $0.pixelsWide < $1.pixelsWide }
        let w = rep.map { $0.pixelsWide } ?? Int(image.size.width.rounded())
        let h = rep.map { $0.pixelsHigh } ?? Int(image.size.height.rounded())
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return "\(w)×\(h) · \(byteString(bytes))"
    }

    nonisolated private static func pdfInfo(for url: URL) -> String? {
        guard let document = PDFDocument(url: url) else { return nil }
        let pages = document.pageCount
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let pageLabel = pages == 1 ? "1 page" : "\(pages) pages"
        return "\(pageLabel) · \(byteString(bytes))"
    }

    nonisolated private static func byteString(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }
}
