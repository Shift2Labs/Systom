import Foundation

/// Which browser pane owns an independent zoom scale.
enum ZoomPane: String, CaseIterable, Identifiable, Sendable {
    case tree
    case list
    case preview

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tree: return "Tree"
        case .list: return "List"
        case .preview: return "Preview"
        }
    }

    var defaultsKey: String {
        switch self {
        case .tree: return "systom.treeZoom"
        case .list: return "systom.listZoom"
        case .preview: return "systom.previewZoom"
        }
    }
}

/// Pure zoom math — clamping, keyboard steps, smooth gesture deltas, formatting, persistence.
enum ZoomLogic {
    static let minimum: Double = 0.75
    static let maximum: Double = 2.0
    static let `default`: Double = 1.0
    /// Keyboard ⌘+/⌘− step (10%).
    static let step: Double = 0.10

    static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return `default` }
        return min(maximum, max(minimum, value))
    }

    /// Snap upward to the next 10% boundary (or +10% when already on a boundary).
    /// Works in integer percent so `1.1` / `2.0` never miss a step from IEEE rounding.
    static func stepIn(_ value: Double) -> Double {
        let units = percentUnits(value)
        let next = ((units / 10) + 1) * 10
        return zoom(fromPercentUnits: next)
    }

    /// Snap downward to the previous 10% boundary (or −10% when already on a boundary).
    static func stepOut(_ value: Double) -> Double {
        let units = percentUnits(value)
        let previous = units % 10 == 0 ? units - 10 : (units / 10) * 10
        return zoom(fromPercentUnits: previous)
    }

    /// Nearest integer percent for the clamped zoom (100 = 100%).
    static func percentUnits(_ value: Double) -> Int {
        Int((clamp(value) * 100).rounded())
    }

    static func zoom(fromPercentUnits units: Int) -> Double {
        clamp(Double(units) / 100.0)
    }

    /// Continuous adjustment for pinch / ⌘-scroll (no snapping).
    static func adjustSmooth(_ value: Double, by delta: Double) -> Double {
        guard delta.isFinite else { return clamp(value) }
        return clamp(value + delta)
    }

    /// Magnify gesture: `magnification` is a relative factor (e.g. 0.05 ≈ +5%).
    static func applyMagnification(_ value: Double, magnification: Double) -> Double {
        guard magnification.isFinite else { return clamp(value) }
        return clamp(value * (1.0 + magnification))
    }

    /// ⌘-scroll: positive `scrollingDeltaY` (fingers up / wheel away) zooms in.
    static func deltaForScroll(scrollingDeltaY: Double, precise: Bool) -> Double {
        guard scrollingDeltaY.isFinite, scrollingDeltaY != 0 else { return 0 }
        if precise {
            // Trackpad: small continuous steps.
            return scrollingDeltaY * 0.008
        }
        // Mouse wheel: chunkier notches.
        let sign: Double = scrollingDeltaY > 0 ? 1 : -1
        return sign * 0.05
    }

    static func percentage(_ value: Double) -> Int {
        Int((clamp(value) * 100).rounded())
    }

    static func percentageString(_ value: Double) -> String {
        "\(percentage(value))%"
    }

    static func hudLabel(pane: ZoomPane, zoom: Double) -> String {
        "\(pane.title) \(percentageString(zoom))"
    }

    // MARK: - Persistence helpers (injectable defaults for tests)

    static func load(from defaults: UserDefaults, key: String) -> Double {
        guard defaults.object(forKey: key) != nil else { return `default` }
        return clamp(defaults.double(forKey: key))
    }

    static func save(_ value: Double, to defaults: UserDefaults, key: String) {
        defaults.set(clamp(value), forKey: key)
    }

    static func load(from defaults: UserDefaults, pane: ZoomPane) -> Double {
        load(from: defaults, key: pane.defaultsKey)
    }

    static func save(_ value: Double, to defaults: UserDefaults, pane: ZoomPane) {
        save(value, to: defaults, key: pane.defaultsKey)
    }
}

// MARK: - Layout metrics (base sizes × zoom)

extension ZoomLogic {
    struct TreeMetrics: Equatable, Sendable {
        var iconSize: CGFloat
        var nameSize: CGFloat
        var rowVerticalPadding: CGFloat
        var rowHorizontalPadding: CGFloat
        var labelSpacing: CGFloat
        var sectionHeaderSize: CGFloat
        var captionSize: CGFloat

        static func at(_ zoom: Double) -> TreeMetrics {
            let z = CGFloat(clamp(zoom))
            return TreeMetrics(
                iconSize: 11 * z,
                nameSize: 12 * z,
                rowVerticalPadding: 2 * z,
                rowHorizontalPadding: 4 * z,
                labelSpacing: 6 * z,
                sectionHeaderSize: 11 * z,
                captionSize: 10 * z
            )
        }
    }

    struct ListMetrics: Equatable, Sendable {
        var rowHeight: CGFloat
        var intercellHeight: CGFloat
        var nameFontSize: CGFloat
        var secondaryFontSize: CGFloat
        var iconSize: CGFloat
        var badgeSize: CGFloat

        static func at(_ zoom: Double) -> ListMetrics {
            let z = CGFloat(clamp(zoom))
            return ListMetrics(
                rowHeight: 22 * z,
                intercellHeight: 2 * z,
                nameFontSize: 12 * z,
                secondaryFontSize: 11 * z,
                iconSize: 14 * z,
                badgeSize: 12 * z
            )
        }
    }

    struct IconMetrics: Equatable, Sendable {
        var columnMin: CGFloat
        var columnMax: CGFloat
        var gridSpacing: CGFloat
        var symbolSize: CGFloat
        var symbolFrameWidth: CGFloat
        var symbolFrameHeight: CGFloat
        var badgeSize: CGFloat
        var labelSize: CGFloat
        var labelMaxWidth: CGFloat
        var cellWidth: CGFloat
        var cellHeight: CGFloat
        var cellPadding: CGFloat
        var stackSpacing: CGFloat

        static func at(_ zoom: Double) -> IconMetrics {
            let z = CGFloat(clamp(zoom))
            return IconMetrics(
                columnMin: 88 * z,
                columnMax: 120 * z,
                gridSpacing: 12 * z,
                symbolSize: 36 * z,
                symbolFrameWidth: 64 * z,
                symbolFrameHeight: 52 * z,
                badgeSize: 11 * z,
                labelSize: 11 * z,
                labelMaxWidth: 88 * z,
                cellWidth: 96 * z,
                cellHeight: 100 * z,
                cellPadding: 6 * z,
                stackSpacing: 6 * z
            )
        }
    }

    struct PreviewTextMetrics: Equatable, Sendable {
        var monoSize: CGFloat
        var proportionalSize: CGFloat

        static func at(_ zoom: Double) -> PreviewTextMetrics {
            let z = CGFloat(clamp(zoom))
            return PreviewTextMetrics(
                monoSize: 12 * z,
                proportionalSize: 13 * z
            )
        }
    }
}
