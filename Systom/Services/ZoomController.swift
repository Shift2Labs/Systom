import AppKit
import SwiftUI

/// Tracks which pane last received click/focus for keyboard zoom shortcuts.
@MainActor
final class PaneFocusState: ObservableObject {
    static let shared = PaneFocusState()

    @Published var activePane: ZoomPane = .list

    func activate(_ pane: ZoomPane) {
        if activePane != pane {
            activePane = pane
        }
    }
}

/// Transient zoom percentage pill shown after a zoom change.
@MainActor
final class ZoomHUDState: ObservableObject {
    static let shared = ZoomHUDState()

    @Published private(set) var message: String?
    private var hideWorkItem: DispatchWorkItem?

    func show(pane: ZoomPane, zoom: Double) {
        present(ZoomLogic.hudLabel(pane: pane, zoom: zoom))
    }

    func showAllReset() {
        present("All \(ZoomLogic.percentageString(ZoomLogic.default))")
    }

    func clear() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        message = nil
    }

    private func present(_ text: String) {
        message = text
        hideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.message = nil
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }
}

/// Menu / keyboard / gesture entry points that mutate `AppPreferences` zoom and show the HUD.
@MainActor
enum ZoomActions {
    static func zoomIn(pane: ZoomPane? = nil) {
        apply(pane: pane) { preferences, target in
            preferences.zoomIn(pane: target)
        }
    }

    static func zoomOut(pane: ZoomPane? = nil) {
        apply(pane: pane) { preferences, target in
            preferences.zoomOut(pane: target)
        }
    }

    static func resetCurrent(pane: ZoomPane? = nil) {
        apply(pane: pane) { preferences, target in
            preferences.resetZoom(pane: target)
        }
    }

    static func resetAll() {
        AppPreferences.shared.resetAllZoom()
        ZoomHUDState.shared.showAllReset()
    }

    /// Smooth gesture adjustment for the pane under the pointer.
    static func adjustSmooth(pane: ZoomPane, by delta: Double) {
        let preferences = AppPreferences.shared
        let before = preferences.zoom(for: pane)
        preferences.adjustZoom(pane: pane, by: delta)
        let after = preferences.zoom(for: pane)
        if after != before {
            PaneFocusState.shared.activate(pane)
            ZoomHUDState.shared.show(pane: pane, zoom: after)
        }
    }

    /// Pinch magnification for the pane under the pointer.
    static func applyMagnification(pane: ZoomPane, magnification: Double) {
        let preferences = AppPreferences.shared
        let before = preferences.zoom(for: pane)
        preferences.applyMagnification(pane: pane, magnification: magnification)
        let after = preferences.zoom(for: pane)
        if after != before {
            PaneFocusState.shared.activate(pane)
            ZoomHUDState.shared.show(pane: pane, zoom: after)
        }
    }

    private static func apply(pane: ZoomPane?, mutate: (AppPreferences, ZoomPane) -> Void) {
        let preferences = AppPreferences.shared
        let target = pane ?? PaneFocusState.shared.activePane
        let before = preferences.zoom(for: target)
        mutate(preferences, target)
        let after = preferences.zoom(for: target)
        if after != before || pane == nil {
            ZoomHUDState.shared.show(pane: target, zoom: after)
        }
    }
}

// MARK: - Pane hit-testing markers

/// Tags an AppKit subtree so the zoom gesture monitor can resolve which pane the pointer is over.
enum ZoomPaneTag {
    static let tree = "systom.zoom.tree"
    static let list = "systom.zoom.list"
    static let preview = "systom.zoom.preview"
    /// Native media previews that own their own pinch magnification.
    static let nativeMediaPreview = "systom.zoom.nativeMedia"

    static func pane(for identifier: String?) -> ZoomPane? {
        switch identifier {
        case tree: return .tree
        case list: return .list
        case preview: return .preview
        default: return nil
        }
    }
}

/// Invisible marker view placed in each pane for hit-testing.
final class ZoomPaneMarkerView: NSView {
    var paneIdentifier: String = ""
    var isNativeMediaPreview = false

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var acceptsFirstResponder: Bool { false }
}

struct ZoomPaneMarker: NSViewRepresentable {
    var pane: ZoomPane
    var isNativeMediaPreview: Bool = false

    func makeNSView(context: Context) -> ZoomPaneMarkerView {
        let view = ZoomPaneMarkerView()
        view.paneIdentifier = identifier
        view.isNativeMediaPreview = isNativeMediaPreview
        view.identifier = NSUserInterfaceItemIdentifier(identifier)
        return view
    }

    func updateNSView(_ nsView: ZoomPaneMarkerView, context: Context) {
        nsView.paneIdentifier = identifier
        nsView.isNativeMediaPreview = isNativeMediaPreview
        nsView.identifier = NSUserInterfaceItemIdentifier(identifier)
    }

    private var identifier: String {
        switch pane {
        case .tree: return ZoomPaneTag.tree
        case .list: return ZoomPaneTag.list
        case .preview: return ZoomPaneTag.preview
        }
    }
}

extension View {
    /// Record this pane as active on click and expose a hit-test marker for gestures.
    func zoomPane(_ pane: ZoomPane, isNativeMediaPreview: Bool = false) -> some View {
        self
            .background(ZoomPaneMarker(pane: pane, isNativeMediaPreview: isNativeMediaPreview))
            .simultaneousGesture(
                TapGesture().onEnded {
                    PaneFocusState.shared.activate(pane)
                }
            )
    }
}

// MARK: - Gesture monitor

/// Local NSEvent monitor for trackpad pinch and ⌘-scroll zoom, scoped to key Systom windows.
struct ZoomGestureMonitor: NSViewRepresentable {
    func makeNSView(context: Context) -> MonitorView {
        MonitorView()
    }

    func updateNSView(_ nsView: MonitorView, context: Context) {}

    final class MonitorView: NSView {
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            installIfNeeded()
        }

        private func installIfNeeded() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.magnify, .scrollWheel, .leftMouseDown]
            ) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard window?.isKeyWindow == true else { return event }
            guard let paneInfo = paneUnderCursor(for: event) else { return event }

            switch event.type {
            case .leftMouseDown:
                // Record the clicked pane for keyboard zoom; never consume the click.
                PaneFocusState.shared.activate(paneInfo.pane)
                return event

            case .magnify:
                // Let PreviewImageView / PreviewPDFView own native pinch.
                if paneInfo.isNativeMedia {
                    return event
                }
                ZoomActions.applyMagnification(pane: paneInfo.pane, magnification: event.magnification)
                return nil

            case .scrollWheel:
                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                // ⌘ alone — not with shift/option/control.
                guard mods == .command else { return event }
                let delta = ZoomLogic.deltaForScroll(
                    scrollingDeltaY: event.scrollingDeltaY,
                    precise: event.hasPreciseScrollingDeltas
                )
                guard delta != 0 else { return nil }
                ZoomActions.adjustSmooth(pane: paneInfo.pane, by: delta)
                return nil

            default:
                return event
            }
        }

        private struct PaneHit {
            var pane: ZoomPane
            var isNativeMedia: Bool
        }

        private func paneUnderCursor(for event: NSEvent) -> PaneHit? {
            guard let hostWindow = window ?? NSApp.keyWindow else { return nil }
            let pointInWindow = event.locationInWindow
            guard let content = hostWindow.contentView else { return nil }
            let hit = content.hitTest(pointInWindow)

            // Walk the responder / superview chain for a marker, or scan markers by frame.
            if let fromHit = findPane(startingAt: hit) {
                return fromHit
            }
            return findPaneByFrame(in: content, pointInWindow: pointInWindow)
        }

        private func findPane(startingAt view: NSView?) -> PaneHit? {
            var current = view
            var nativeMedia = false
            while let node = current {
                if let marker = node as? ZoomPaneMarkerView,
                   let pane = ZoomPaneTag.pane(for: marker.paneIdentifier) {
                    return PaneHit(pane: pane, isNativeMedia: marker.isNativeMediaPreview || nativeMedia)
                }
                if node.identifier?.rawValue == ZoomPaneTag.nativeMediaPreview {
                    nativeMedia = true
                }
                if let pane = ZoomPaneTag.pane(for: node.identifier?.rawValue) {
                    return PaneHit(pane: pane, isNativeMedia: nativeMedia)
                }
                current = node.superview
            }
            return nil
        }

        private func findPaneByFrame(in root: NSView, pointInWindow: NSPoint) -> PaneHit? {
            var best: (marker: ZoomPaneMarkerView, area: CGFloat)?
            collectMarkers(in: root) { marker in
                let rect = marker.convert(marker.bounds, to: nil)
                guard rect.contains(pointInWindow) else { return }
                let area = rect.width * rect.height
                if let existing = best {
                    // Prefer the smallest containing marker (most specific pane).
                    if area < existing.area {
                        best = (marker, area)
                    }
                } else {
                    best = (marker, area)
                }
            }
            guard let marker = best?.marker,
                  let pane = ZoomPaneTag.pane(for: marker.paneIdentifier) else { return nil }
            return PaneHit(pane: pane, isNativeMedia: marker.isNativeMediaPreview)
        }

        private func collectMarkers(in view: NSView, visit: (ZoomPaneMarkerView) -> Void) {
            if let marker = view as? ZoomPaneMarkerView {
                visit(marker)
            }
            for child in view.subviews {
                collectMarkers(in: child, visit: visit)
            }
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

/// Lightweight zoom percentage pill.
struct ZoomHUDView: View {
    @ObservedObject private var hud = ZoomHUDState.shared

    var body: some View {
        ZStack {
            if let message = hud.message {
                Text(message)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Capsule(style: .continuous)
                            .fill(.ultraThinMaterial)
                            .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .accessibilityLabel(message)
            }
        }
        .animation(.easeOut(duration: 0.15), value: hud.message)
    }
}
