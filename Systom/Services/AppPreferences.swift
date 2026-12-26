import Foundation
import SwiftUI

@MainActor
final class AppPreferences: ObservableObject {
    static let shared = AppPreferences()

    @Published var showPreviewPanel: Bool {
        didSet { defaults.set(showPreviewPanel, forKey: Keys.showPreview) }
    }

    /// List/Icons segmented control + name filter strip above the file pane.
    @Published var showViewFilterBar: Bool {
        didSet { defaults.set(showViewFilterBar, forKey: Keys.showViewFilterBar) }
    }

    @Published var confirmBeforeMove: Bool {
        didSet { defaults.set(confirmBeforeMove, forKey: Keys.confirmMove) }
    }

    @Published var confirmBeforeDelete: Bool {
        didSet { defaults.set(confirmBeforeDelete, forKey: Keys.confirmDelete) }
    }

    typealias SortColumn = FileSort.Column

    enum FileViewMode: String, CaseIterable, Identifiable {
        case list
        case icons

        var id: String { rawValue }

        var title: String {
            switch self {
            case .list: return "List"
            case .icons: return "Icons"
            }
        }
    }

    @Published var sortColumn: SortColumn {
        didSet { defaults.set(sortColumn.rawValue, forKey: Keys.sortColumn) }
    }

    @Published var sortAscending: Bool {
        didSet { defaults.set(sortAscending, forKey: Keys.sortAscending) }
    }

    @Published var fileViewMode: FileViewMode {
        didSet { defaults.set(fileViewMode.rawValue, forKey: Keys.fileViewMode) }
    }

    @Published var appearanceMode: AppearanceMode {
        didSet {
            defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode)
            AppearanceApplier.apply(appearanceMode)
        }
    }

    /// Regex rules that enlist files for text preview and optional format/colorization.
    @Published var previewFileRules: [PreviewFileRule] {
        didSet { savePreviewFileRules() }
    }

    /// Per-theme (`light` / `dark`) syntax palette overrides. Missing key → catalog default.
    @Published var syntaxPaletteOverrides: [String: SyntaxPalette] {
        didSet { saveSyntaxPaletteOverrides() }
    }

    /// Default terminal for Claude Code (Terminal) harness launches.
    @Published var preferredTerminal: TerminalApp {
        didSet { defaults.set(preferredTerminal.rawValue, forKey: Keys.preferredTerminal) }
    }

    /// When true, Claude Code multi-dir launches set `CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD=1`.
    @Published var loadClaudeMDFromAddedDirectories: Bool {
        didSet { defaults.set(loadClaudeMDFromAddedDirectories, forKey: Keys.loadClaudeMD) }
    }

    /// Days to keep unpinned Open With history (0 = no age pruning).
    @Published var openWithHistoryRetentionDays: Int {
        didSet { defaults.set(openWithHistoryRetentionDays, forKey: Keys.historyRetentionDays) }
    }

    /// Max unpinned Open With history entries (pinned never age out / count separately).
    @Published var openWithHistoryMaxUnpinned: Int {
        didSet { defaults.set(openWithHistoryMaxUnpinned, forKey: Keys.historyMaxUnpinned) }
    }

    /// Sidebar + directory tree font/icon scale (0.75…2.0).
    @Published var treeZoom: Double {
        didSet { ZoomLogic.save(treeZoom, to: defaults, pane: .tree) }
    }

    /// File list + icon grid scale (0.75…2.0).
    @Published var listZoom: Double {
        didSet { ZoomLogic.save(listZoom, to: defaults, pane: .list) }
    }

    /// Preview text / Markdown / media scale (0.75…2.0).
    @Published var previewZoom: Double {
        didSet { ZoomLogic.save(previewZoom, to: defaults, pane: .preview) }
    }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let showPreview = "systom.showPreviewPanel"
        static let showViewFilterBar = "systom.showViewFilterBar"
        static let confirmMove = "systom.confirmBeforeMove"
        static let confirmDelete = "systom.confirmBeforeDelete"
        static let sortColumn = "systom.sortColumn"
        static let sortAscending = "systom.sortAscending"
        static let fileViewMode = "systom.fileViewMode"
        static let appearanceMode = "systom.appearanceMode"
        static let previewFileRules = "systom.previewFileRules"
        static let syntaxPaletteOverrides = "systom.syntaxPaletteOverrides"
        static let preferredTerminal = "systom.preferredTerminal"
        static let loadClaudeMD = "systom.loadClaudeMDFromAddedDirectories"
        static let historyRetentionDays = "systom.openWithHistory.retentionDays"
        static let historyMaxUnpinned = "systom.openWithHistory.maxUnpinned"
    }

    init() {
        showPreviewPanel = defaults.object(forKey: Keys.showPreview) as? Bool ?? false
        // Hidden by default — View → View & Filter Bar (or toolbar) when needed.
        showViewFilterBar = defaults.object(forKey: Keys.showViewFilterBar) as? Bool ?? false
        confirmBeforeMove = defaults.object(forKey: Keys.confirmMove) as? Bool ?? true
        confirmBeforeDelete = defaults.object(forKey: Keys.confirmDelete) as? Bool ?? true
        if let raw = defaults.string(forKey: Keys.sortColumn),
           let column = SortColumn(rawValue: raw) {
            sortColumn = column
        } else {
            sortColumn = .name
        }
        sortAscending = defaults.object(forKey: Keys.sortAscending) as? Bool ?? true
        if let raw = defaults.string(forKey: Keys.fileViewMode),
           let mode = FileViewMode(rawValue: raw) {
            fileViewMode = mode
        } else {
            fileViewMode = .list
        }
        if let raw = defaults.string(forKey: Keys.appearanceMode),
           let mode = AppearanceMode(rawValue: raw) {
            appearanceMode = mode
        } else {
            appearanceMode = .system
        }
        if let raw = defaults.string(forKey: Keys.preferredTerminal),
           let terminal = TerminalApp(rawValue: raw) {
            preferredTerminal = terminal
        } else {
            preferredTerminal = TerminalLaunchBuilder.preferredDefault()
        }
        loadClaudeMDFromAddedDirectories =
            defaults.object(forKey: Keys.loadClaudeMD) as? Bool ?? false
        openWithHistoryRetentionDays =
            defaults.object(forKey: Keys.historyRetentionDays) as? Int ?? 30
        openWithHistoryMaxUnpinned =
            defaults.object(forKey: Keys.historyMaxUnpinned) as? Int ?? 40
        treeZoom = ZoomLogic.load(from: defaults, pane: .tree)
        listZoom = ZoomLogic.load(from: defaults, pane: .list)
        previewZoom = ZoomLogic.load(from: defaults, pane: .preview)
        previewFileRules = Self.loadPreviewFileRules(from: defaults)
        syntaxPaletteOverrides = Self.loadSyntaxPaletteOverrides(from: defaults)
        AppearanceApplier.apply(appearanceMode)
    }

    func zoom(for pane: ZoomPane) -> Double {
        switch pane {
        case .tree: return treeZoom
        case .list: return listZoom
        case .preview: return previewZoom
        }
    }

    func setZoom(_ value: Double, for pane: ZoomPane) {
        let clamped = ZoomLogic.clamp(value)
        switch pane {
        case .tree: treeZoom = clamped
        case .list: listZoom = clamped
        case .preview: previewZoom = clamped
        }
    }

    func zoomIn(pane: ZoomPane) {
        setZoom(ZoomLogic.stepIn(zoom(for: pane)), for: pane)
    }

    func zoomOut(pane: ZoomPane) {
        setZoom(ZoomLogic.stepOut(zoom(for: pane)), for: pane)
    }

    func resetZoom(pane: ZoomPane) {
        setZoom(ZoomLogic.default, for: pane)
    }

    func resetAllZoom() {
        treeZoom = ZoomLogic.default
        listZoom = ZoomLogic.default
        previewZoom = ZoomLogic.default
    }

    func adjustZoom(pane: ZoomPane, by delta: Double) {
        setZoom(ZoomLogic.adjustSmooth(zoom(for: pane), by: delta), for: pane)
    }

    func applyMagnification(pane: ZoomPane, magnification: Double) {
        setZoom(ZoomLogic.applyMagnification(zoom(for: pane), magnification: magnification), for: pane)
    }

    func syntaxPalette(forThemeID id: String, default defaultPalette: SyntaxPalette) -> SyntaxPalette {
        syntaxPaletteOverrides[id] ?? defaultPalette
    }

    func setSyntaxPalette(_ palette: SyntaxPalette, forThemeID id: String) {
        syntaxPaletteOverrides[id] = palette
    }

    func resetSyntaxPalette(forThemeID id: String) {
        syntaxPaletteOverrides[id] = nil
    }

    func resetAllSyntaxPalettes() {
        syntaxPaletteOverrides = [:]
    }

    func toggleSort(column: SortColumn) {
        if sortColumn == column {
            sortAscending.toggle()
        } else {
            sortColumn = column
            sortAscending = true
        }
    }

    func addPreviewFileRule(
        pattern: String = #"(?i)\.example$"#,
        treatment: PreviewTreatment = .text,
        formatterID: UUID? = nil
    ) {
        previewFileRules.append(
            PreviewFileRule(
                pattern: pattern,
                treatment: treatment,
                formatterID: formatterID,
                enabled: true
            )
        )
    }

    func removePreviewFileRule(id: UUID) {
        previewFileRules.removeAll { $0.id == id }
    }

    func updatePreviewFileRule(_ rule: PreviewFileRule) {
        guard let index = previewFileRules.firstIndex(where: { $0.id == rule.id }) else { return }
        previewFileRules[index] = rule
    }

    func movePreviewFileRule(id: UUID, direction: Int) {
        guard let index = previewFileRules.firstIndex(where: { $0.id == id }) else { return }
        let newIndex = index + direction
        guard previewFileRules.indices.contains(newIndex) else { return }
        previewFileRules.move(fromOffsets: IndexSet(integer: index), toOffset: direction > 0 ? newIndex + 1 : newIndex)
    }

    private func savePreviewFileRules() {
        guard let data = try? JSONEncoder().encode(previewFileRules) else { return }
        defaults.set(data, forKey: Keys.previewFileRules)
    }

    private static func loadPreviewFileRules(from defaults: UserDefaults) -> [PreviewFileRule] {
        guard let data = defaults.data(forKey: Keys.previewFileRules),
              let rules = try? JSONDecoder().decode([PreviewFileRule].self, from: data) else {
            return []
        }
        return rules
    }

    private func saveSyntaxPaletteOverrides() {
        guard let data = try? JSONEncoder().encode(syntaxPaletteOverrides) else { return }
        defaults.set(data, forKey: Keys.syntaxPaletteOverrides)
    }

    private static func loadSyntaxPaletteOverrides(from defaults: UserDefaults) -> [String: SyntaxPalette] {
        guard let data = defaults.data(forKey: Keys.syntaxPaletteOverrides),
              let map = try? JSONDecoder().decode([String: SyntaxPalette].self, from: data) else {
            return [:]
        }
        return map
    }
}
