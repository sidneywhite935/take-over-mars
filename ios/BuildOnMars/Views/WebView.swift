import SwiftUI
import WebKit

/// A WKWebView that loads the bundled `Web/index.html` (the game).
///
/// - `allowsContentJavaScript` is on: the whole game is JavaScript/canvas.
/// - Touches are delivered immediately (`delaysContentTouches = false`):
///   the flight phase is a drag-to-fly game, and the default touch delay
///   reads as lag. A drag can cancel a tap, and the page never scrolls.
/// - Nothing is fetched from any server — the game has no backend and
///   works fully offline. (StoreKit talks to Apple's store, as any
///   App Store purchase does; gameplay itself needs no network.)
/// - The "storekit" script message handler (StoreKitBridge) is
///   registered here so the game's shop can run real in-app purchases.
///   The coordinator retains the bridge — WKUserContentController does
///   not retain its handlers.
struct WebView: UIViewRepresentable {
    final class Coordinator {
        let storeKit = StoreKitBridge()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator.storeKit, name: "storekit")

        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.storeKit.webView = webView
        webView.backgroundColor = UIColor(red: 0x1A / 255, green: 0x0B / 255, blue: 0x06 / 255, alpha: 1)
        webView.isOpaque = false
        webView.scrollView.delaysContentTouches = false
        webView.scrollView.canCancelContentTouches = true
        webView.scrollView.bounces = false
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never // true full-bleed: the game draws edge to edge

        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Web") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "storekit")
        coordinator.storeKit.webView = nil
    }
}
