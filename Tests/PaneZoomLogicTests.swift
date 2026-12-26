import Foundation

extension SystomLogicTests {
    static func testPaneZoomClampAndDefaults() {
        expect(ZoomLogic.clamp(1.0) == 1.0, "default zoom stays 1.0")
        expect(ZoomLogic.clamp(0.5) == ZoomLogic.minimum, "clamp floors at 0.75")
        expect(ZoomLogic.clamp(3.0) == ZoomLogic.maximum, "clamp caps at 2.0")
        expect(ZoomLogic.clamp(.nan) == ZoomLogic.default, "NaN falls back to default")
        expect(ZoomLogic.clamp(.infinity) == ZoomLogic.default, "infinity falls back to default")
        expect(ZoomLogic.clamp(-.infinity) == ZoomLogic.default, "-infinity falls back to default")
        expect(ZoomLogic.minimum == 0.75, "minimum is 75%")
        expect(ZoomLogic.maximum == 2.0, "maximum is 200%")
        expect(ZoomLogic.default == 1.0, "default is 100%")
        expect(ZoomLogic.step == 0.10, "keyboard step is 10%")
    }

    static func testPaneZoomKeyboardStepping() {
        expect(near(ZoomLogic.stepIn(1.0), 1.1), "step in from 100% → 110%")
        expect(near(ZoomLogic.stepIn(1.05), 1.1), "step in from mid-step snaps up to 110%")
        expect(near(ZoomLogic.stepIn(1.1), 1.2), "step in from 110% → 120%")
        expect(near(ZoomLogic.stepIn(1.95), 2.0), "step in near max clamps to 200%")
        expect(near(ZoomLogic.stepIn(2.0), 2.0), "step in at max stays 200%")
        expect(near(ZoomLogic.stepIn(0.75), 0.8), "step in from min → 80%")

        expect(near(ZoomLogic.stepOut(1.0), 0.9), "step out from 100% → 90%")
        expect(near(ZoomLogic.stepOut(1.05), 1.0), "step out from mid-step snaps down to 100%")
        expect(near(ZoomLogic.stepOut(0.8), 0.75), "step out from 80% → 70% clamps at 75%")
        expect(near(ZoomLogic.stepOut(0.75), 0.75), "step out at min stays 75%")
        expect(near(ZoomLogic.stepOut(2.0), 1.9), "step out from max → 190%")

        expect(ZoomLogic.percentUnits(1.1) == 110, "1.1 is 110 percent units")
        expect(ZoomLogic.percentUnits(2.0) == 200, "2.0 is 200 percent units")
        expect(near(ZoomLogic.zoom(fromPercentUnits: 190), 1.9), "190 units → 1.9")
    }

    private static func near(_ lhs: Double, _ rhs: Double, epsilon: Double = 1e-9) -> Bool {
        abs(lhs - rhs) < epsilon
    }

    static func testPaneZoomSmoothAndMagnify() {
        expect(abs(ZoomLogic.adjustSmooth(1.0, by: 0.05) - 1.05) < 1e-9, "smooth +5%")
        expect(ZoomLogic.adjustSmooth(1.0, by: -0.5) == 0.75, "smooth zoom out clamps")
        expect(ZoomLogic.adjustSmooth(1.9, by: 0.5) == 2.0, "smooth zoom in clamps")
        expect(ZoomLogic.adjustSmooth(1.0, by: .nan) == 1.0, "NaN delta ignored")

        expect(abs(ZoomLogic.applyMagnification(1.0, magnification: 0.1) - 1.1) < 1e-9,
               "magnify +10% → 110%")
        expect(ZoomLogic.applyMagnification(2.0, magnification: 0.5) == 2.0,
               "magnify at max clamps")
        expect(ZoomLogic.applyMagnification(0.75, magnification: -0.5) == 0.75,
               "magnify at min clamps")

        let trackpad = ZoomLogic.deltaForScroll(scrollingDeltaY: 10, precise: true)
        expect(abs(trackpad - 0.08) < 1e-9, "precise scroll delta scales gently")
        let wheelUp = ZoomLogic.deltaForScroll(scrollingDeltaY: 1, precise: false)
        expect(wheelUp == 0.05, "mouse wheel notch zooms in")
        let wheelDown = ZoomLogic.deltaForScroll(scrollingDeltaY: -3, precise: false)
        expect(wheelDown == -0.05, "mouse wheel notch zooms out")
        expect(ZoomLogic.deltaForScroll(scrollingDeltaY: 0, precise: true) == 0, "zero scroll")
    }

    static func testPaneZoomPercentageFormatting() {
        expect(ZoomLogic.percentage(1.0) == 100, "100%")
        expect(ZoomLogic.percentage(1.1) == 110, "110%")
        expect(ZoomLogic.percentage(0.75) == 75, "75%")
        expect(ZoomLogic.percentage(2.0) == 200, "200%")
        expect(ZoomLogic.percentage(1.149) == 115, "rounds 114.9% → 115%")
        expect(ZoomLogic.percentageString(1.2) == "120%", "percentage string")
        expect(ZoomLogic.hudLabel(pane: .tree, zoom: 1.1) == "Tree 110%", "tree HUD")
        expect(ZoomLogic.hudLabel(pane: .list, zoom: 1.0) == "List 100%", "list HUD")
        expect(ZoomLogic.hudLabel(pane: .preview, zoom: 1.3) == "Preview 130%", "preview HUD")
    }

    static func testPaneZoomPersistence() {
        let suite = "systom.tests.paneZoom.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            expect(false, "failed to create test UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        expect(ZoomLogic.load(from: defaults, pane: .tree) == 1.0, "missing key → default")
        ZoomLogic.save(1.25, to: defaults, pane: .tree)
        expect(abs(ZoomLogic.load(from: defaults, pane: .tree) - 1.25) < 1e-9, "round-trip tree zoom")

        ZoomLogic.save(0.5, to: defaults, pane: .list)
        expect(ZoomLogic.load(from: defaults, pane: .list) == 0.75, "save clamps below min")

        ZoomLogic.save(5.0, to: defaults, pane: .preview)
        expect(ZoomLogic.load(from: defaults, pane: .preview) == 2.0, "save clamps above max")

        defaults.set(0.4, forKey: ZoomPane.tree.defaultsKey)
        expect(ZoomLogic.load(from: defaults, pane: .tree) == 0.75, "load clamps stored out-of-range")

        for pane in ZoomPane.allCases {
            expect(!pane.defaultsKey.isEmpty, "\(pane) has defaults key")
            expect(pane.title.isEmpty == false, "\(pane) has title")
        }
        expect(ZoomPane.tree.title == "Tree", "tree title")
        expect(ZoomPane.list.title == "List", "list title")
        expect(ZoomPane.preview.title == "Preview", "preview title")
    }

    static func testPaneZoomMetricsScale() {
        let tree = ZoomLogic.TreeMetrics.at(1.0)
        expect(tree.iconSize == 11, "tree icon base")
        expect(tree.nameSize == 12, "tree name base")
        let tree2 = ZoomLogic.TreeMetrics.at(2.0)
        expect(tree2.iconSize == 22, "tree icon at 200%")
        expect(tree2.nameSize == 24, "tree name at 200%")

        let list = ZoomLogic.ListMetrics.at(1.0)
        expect(list.rowHeight == 22, "list row height base")
        expect(list.iconSize == 14, "list icon base")
        let listHalf = ZoomLogic.ListMetrics.at(0.75)
        expect(abs(listHalf.rowHeight - 16.5) < 0.01, "list row height at 75%")

        let icons = ZoomLogic.IconMetrics.at(1.0)
        expect(icons.columnMin == 88, "icon column min")
        expect(icons.symbolSize == 36, "icon symbol size")
        let iconsZoom = ZoomLogic.IconMetrics.at(1.5)
        expect(abs(iconsZoom.symbolSize - 54) < 0.01, "icon symbol at 150%")

        let preview = ZoomLogic.PreviewTextMetrics.at(1.0)
        expect(preview.monoSize == 12, "preview mono base")
        expect(preview.proportionalSize == 13, "preview proportional base")
        let previewZoom = ZoomLogic.PreviewTextMetrics.at(1.25)
        expect(abs(previewZoom.monoSize - 15) < 0.01, "preview mono at 125%")
    }

    static func testAppPreferencesZoomAPI() {
        onMainActor {
            let prefs = AppPreferences.shared
            let savedTree = prefs.treeZoom
            let savedList = prefs.listZoom
            let savedPreview = prefs.previewZoom
            defer {
                prefs.treeZoom = savedTree
                prefs.listZoom = savedList
                prefs.previewZoom = savedPreview
            }

            prefs.resetAllZoom()
            expect(prefs.treeZoom == 1.0, "reset all tree")
            expect(prefs.listZoom == 1.0, "reset all list")
            expect(prefs.previewZoom == 1.0, "reset all preview")

            prefs.zoomIn(pane: .list)
            expect(near(prefs.listZoom, 1.1), "prefs zoom in list")
            expect(prefs.treeZoom == 1.0, "tree unchanged by list zoom")

            prefs.zoomIn(pane: .list)
            expect(near(prefs.listZoom, 1.2), "prefs zoom in list again → 120%")

            prefs.zoomOut(pane: .list)
            expect(near(prefs.listZoom, 1.1), "prefs zoom out list → 110%")
            prefs.zoomOut(pane: .list)
            expect(near(prefs.listZoom, 1.0), "prefs zoom out list → 100%")

            prefs.setZoom(1.37, for: .preview)
            expect(abs(prefs.zoom(for: .preview) - 1.37) < 1e-9, "setZoom preview")

            prefs.adjustZoom(pane: .tree, by: 0.2)
            expect(abs(prefs.treeZoom - 1.2) < 1e-9, "adjustZoom tree")

            prefs.applyMagnification(pane: .tree, magnification: 0.1)
            expect(abs(prefs.treeZoom - 1.32) < 1e-9, "applyMagnification tree")

            prefs.resetZoom(pane: .tree)
            expect(prefs.treeZoom == 1.0, "resetZoom tree")

            prefs.setZoom(0.1, for: .list)
            expect(prefs.listZoom == 0.75, "setZoom clamps low")
            prefs.setZoom(9, for: .list)
            expect(prefs.listZoom == 2.0, "setZoom clamps high")
        }
    }
}
