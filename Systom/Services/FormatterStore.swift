import Foundation

@MainActor
final class FormatterStore: ObservableObject {
    static let shared = FormatterStore()

    @Published var formatters: [ContentFormatter] {
        didSet { save() }
    }

    @Published var lastError: String?

    private let fileURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = support.appendingPathComponent("Systom", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("formatters.json")

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([ContentFormatter].self, from: data) {
            formatters = Self.mergingBuiltins(into: decoded)
        } else {
            formatters = ContentFormatter.builtins
        }
        save()
    }

    func formatter(id: UUID) -> ContentFormatter? {
        formatters.first { $0.id == id }
    }

    func add(_ formatter: ContentFormatter = ContentFormatter.makeNodeJSONExample()) {
        var copy = formatter
        if copy.isBuiltin { copy.isBuiltin = false }
        if copy.id == ContentFormatter.jsonID
            || copy.id == ContentFormatter.yamlID
            || copy.id == ContentFormatter.xmlID {
            copy.id = UUID()
        }
        formatters.append(copy)
    }

    func update(_ formatter: ContentFormatter) {
        guard let index = formatters.firstIndex(where: { $0.id == formatter.id }) else { return }
        var next = formatter
        // Keep builtin engine identity stable.
        if formatters[index].isBuiltin {
            next.isBuiltin = true
            next.id = formatters[index].id
            next.kind = formatters[index].kind
        }
        formatters[index] = next
    }

    func remove(id: UUID) {
        formatters.removeAll { $0.id == id && !$0.isBuiltin }
    }

    func move(id: UUID, direction: Int) {
        guard let index = formatters.firstIndex(where: { $0.id == id }) else { return }
        let newIndex = index + direction
        guard formatters.indices.contains(newIndex) else { return }
        formatters.move(
            fromOffsets: IndexSet(integer: index),
            toOffset: direction > 0 ? newIndex + 1 : newIndex
        )
    }

    /// First formatter whose matchPatterns hit `url` (list order).
    func matchingFormatter(for url: URL) -> ContentFormatter? {
        formatters.first { $0.matches(url) }
    }

    private static func mergingBuiltins(into saved: [ContentFormatter]) -> [ContentFormatter] {
        var byID = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0) })
        for builtin in ContentFormatter.builtins {
            if var existing = byID[builtin.id] {
                existing.isBuiltin = true
                existing.kind = builtin.kind
                if existing.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    existing.name = builtin.name
                }
                byID[builtin.id] = existing
            } else {
                byID[builtin.id] = builtin
            }
        }
        // Preserve saved order, then append any missing builtins.
        var ordered: [ContentFormatter] = []
        var seen = Set<UUID>()
        for item in saved {
            if let value = byID[item.id] {
                ordered.append(value)
                seen.insert(item.id)
            }
        }
        for builtin in ContentFormatter.builtins where !seen.contains(builtin.id) {
            ordered.insert(builtin, at: 0)
        }
        return ordered
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(formatters)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            lastError = "Failed to save formatters: \(error.localizedDescription)"
        }
    }
}
