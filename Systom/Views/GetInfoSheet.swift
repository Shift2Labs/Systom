import AppKit
import SwiftUI

struct GetInfoSheet: View {
    let urls: [URL]
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if urls.count == 1, let url = urls.first {
                        singleInfo(url)
                    } else {
                        multiInfo
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 420, height: 360)
    }

    private var title: String {
        if urls.count == 1 {
            return urls[0].lastPathComponent
        }
        return "\(urls.count) Items"
    }

    @ViewBuilder
    private func singleInfo(_ url: URL) -> some View {
        let info = ItemInfo(url: url)
        infoRow("Name", info.name)
        infoRow("Kind", info.kind)
        if let link = info.symlinkText {
            infoRow("Alias / Symlink", link)
        }
        infoRow("Size", info.sizeText)
        if let count = info.itemCountText {
            infoRow("Contents", count)
        }
        infoRow("Created", info.createdText)
        infoRow("Modified", info.modifiedText)
        infoRow("Permissions", info.permissionsText)
        infoRow("Path", info.path)
            .textSelection(.enabled)
    }

    private var multiInfo: some View {
        let infos = urls.map { ItemInfo(url: $0) }
        let total = infos.reduce(Int64(0)) { $0 + ($1.byteSize ?? 0) }
        let dirs = infos.filter(\.isDirectory).count
        let files = infos.count - dirs
        return VStack(alignment: .leading, spacing: 16) {
            infoRow("Items", "\(files) files, \(dirs) folders")
            infoRow("Total size", ByteCountFormatter.string(fromByteCount: total, countStyle: .file))
            Divider()
            ForEach(urls, id: \.self) { url in
                Text(url.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.body)
                .textSelection(.enabled)
        }
    }
}

private struct ItemInfo {
    let url: URL
    let name: String
    let isDirectory: Bool
    let kind: String
    let symlinkText: String?
    let byteSize: Int64?
    let sizeText: String
    let itemCountText: String?
    let createdText: String
    let modifiedText: String
    let permissionsText: String
    let path: String

    init(url: URL) {
        self.url = url
        self.name = url.lastPathComponent
        self.path = url.path

        let values = try? url.resourceValues(forKeys: [
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .creationDateKey,
            .contentModificationDateKey,
            .typeIdentifierKey,
            .localizedTypeDescriptionKey,
            .fileResourceIdentifierKey,
        ])
        let isDir = values?.isDirectory == true
        self.isDirectory = isDir

        if values?.isSymbolicLink == true,
           let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) {
            self.symlinkText = dest
        } else {
            self.symlinkText = nil
        }

        if let desc = values?.localizedTypeDescription, !desc.isEmpty {
            self.kind = values?.isSymbolicLink == true ? "\(desc) (symlink)" : desc
        } else if isDir {
            self.kind = values?.isSymbolicLink == true ? "Folder (symlink)" : "Folder"
        } else {
            let base = url.pathExtension.isEmpty ? "Document" : url.pathExtension.uppercased() + " file"
            self.kind = values?.isSymbolicLink == true ? "\(base) (symlink)" : base
        }

        if isDir {
            let contents = (try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: nil,
                options: [.skipsPackageDescendants]
            )) ?? []
            self.itemCountText = "\(contents.count) items"
            // Approximate folder size: immediate children file sizes only (fast).
            var total: Int64 = 0
            for child in contents {
                if let size = try? child.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    total += Int64(size)
                }
            }
            self.byteSize = total
            self.sizeText = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                + " on disk (immediate)"
        } else {
            self.itemCountText = nil
            let size = Int64(values?.fileSize ?? 0)
            self.byteSize = size
            self.sizeText = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }

        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        self.createdText = values?.creationDate.map { df.string(from: $0) } ?? "—"
        self.modifiedText = values?.contentModificationDate.map { df.string(from: $0) } ?? "—"

        var perms = "—"
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let posix = attrs[.posixPermissions] as? NSNumber {
            let mode = posix.uint16Value
            perms = String(format: "%o", mode) + "  " + Self.symbolic(mode)
        }
        self.permissionsText = perms
    }

    private static func symbolic(_ mode: UInt16) -> String {
        var chars: [Character] = []
        let flags: [(UInt16, Character)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x"),
        ]
        for (bit, ch) in flags {
            chars.append(mode & bit != 0 ? ch : "-")
        }
        return String(chars)
    }
}
