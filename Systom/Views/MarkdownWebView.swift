import AppKit
import SwiftUI
import WebKit

/// Renders Markdown as HTML in WKWebView using the active `AppTheme`.
struct MarkdownWebView: NSViewRepresentable {
    var markdown: String
    var title: String
    var theme: AppTheme
    var zoom: Double = ZoomLogic.default

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.suppressesIncrementalRendering = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = context.coordinator
        webView.pageZoom = CGFloat(ZoomLogic.clamp(zoom))
        #if DEBUG
        if #available(macOS 13.3, *) {
            webView.isInspectable = true
        }
        #endif
        context.coordinator.webView = webView
        load(into: webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.webView = webView
        // Apply zoom without forcing a document reload.
        let clamped = CGFloat(ZoomLogic.clamp(zoom))
        if abs(webView.pageZoom - clamped) > 0.000_1 {
            webView.pageZoom = clamped
        }
        let fingerprint = "\(theme.id)-\(title.hashValue)-\(markdown.hashValue)"
        guard context.coordinator.lastFingerprint != fingerprint else { return }
        context.coordinator.lastFingerprint = fingerprint
        load(into: webView)
    }

    private func load(into webView: WKWebView) {
        let body = MarkdownHTML.convert(markdown)
        let html = MarkdownHTML.document(bodyHTML: body, title: title, theme: theme)
        webView.loadHTMLString(html, baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?
        var lastFingerprint: String?

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            // Allow initial HTML load; open external links in the browser.
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
