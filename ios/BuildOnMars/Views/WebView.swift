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
///
/// - Subscription bridge (v10): the game's paywall gate
///   (`window.MarsStore` in Web/index.html) talks to StoreManager
///   (StoreKit) through the Coordinator below:
///   - Web -> native: `webkit.messageHandlers.marsStore` with
///     `{action: "refresh" | "purchase" | "restore"}`.
///   - Native -> web: `MarsStore.receiveState({subscribed, price,
///     productAvailable, productID, message?})`, pushed when the page
///     finishes loading and whenever StoreKit state changes.
struct WebView: UIViewRepresentable {
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        static let storeHandlerName = "marsStore"

        let storeKit = StoreKitBridge()
        let store = StoreManager()
        private weak var webView: WKWebView?

        func attach(_ webView: WKWebView) {
            self.webView = webView
            store.onStateChange = { [weak self] in
                self?.pushStoreState()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            pushStoreState()
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == Self.storeHandlerName,
                  let body = message.body as? [String: Any],
                  let action = body["action"] as? String else { return }
            switch action {
            case "refresh":
                pushStoreState()
            case "purchase":
                Task { @MainActor in
                    switch await store.purchase() {
                    case .success:
                        pushStoreState(message: "You're subscribed — welcome in, Commander.")
                    case .pending:
                        pushStoreState(message: "Your purchase is pending approval. The game unlocks as soon as Apple confirms it.")
                    case .cancelled:
                        pushStoreState(message: "Purchase cancelled — nothing was charged.")
                    case .unavailable:
                        pushStoreState(message: "The subscription isn't available right now. Check your connection and try again.")
                    }
                }
            case "restore":
                Task { @MainActor in
                    let found = await store.restore()
                    pushStoreState(message: found
                        ? "Purchases restored — you're subscribed."
                        : "No active subscription found for this Apple ID.")
                }
            default:
                break
            }
        }

        /// Push the current StoreKit state into the page's gate.
        func pushStoreState(message: String? = nil) {
            guard let webView else { return }
            let state = store.stateForWeb(statusMessage: message)
            guard let data = try? JSONSerialization.data(withJSONObject: state),
                  let json = String(data: data, encoding: .utf8) else { return }
            let js = "window.MarsStore && window.MarsStore.receiveState(\(json));"
            DispatchQueue.main.async {
                webView.evaluateJavaScript(js)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator.storeKit, name: "storekit")
        config.userContentController.add(context.coordinator, name: Coordinator.storeHandlerName)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.attach(webView)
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
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: Coordinator.storeHandlerName)
        coordinator.storeKit.webView = nil
    }
}
