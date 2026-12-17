import Foundation
import StoreKit
import WebKit

/// StoreKitBridge — the native half of the game's shop (v8.6).
///
/// The web game (`Web/index.html`) talks to this object through a
/// WKScriptMessageHandler named "storekit". The contract:
///
/// JS -> native (message.body is a dictionary):
///   { action: "products", productIds: [String] }  fetch product info
///   { action: "buy",      productId: String }     run a purchase
///   { action: "restore" }                         AppStore.sync + entitlements
///   { action: "owned" }                           report entitlements
///
/// Native -> JS (evaluateJavaScript, always on the main thread):
///   window.__storekitProducts([{id, displayPrice, displayName, description}])
///   window.__storekitResult(productId, status, errorOrNull)
///       status: "success" | "cancelled" | "failed" | "deferred"
///   window.__storekitOwned([productId, ...])      current entitlements
///
/// The game unlocks an item ONLY on a "success" result (or when the
/// product shows up in the entitlements list). All 13 products are
/// non-consumables, so entitlements + restore cover ownership fully.
/// A Transaction.updates listener runs for the app's lifetime so
/// Ask-to-Buy approvals and purchases completed outside the page
/// still finish and are reported into the game.
final class StoreKitBridge: NSObject, WKScriptMessageHandler {

    /// Set by WebView right after the WKWebView exists (the handler
    /// must be registered on the configuration BEFORE the web view is
    /// created, so the back-reference is wired up just after).
    weak var webView: WKWebView?

    private var products: [String: Product] = [:]
    private var updatesTask: Task<Void, Never>?

    override init() {
        super.init()
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                guard case .verified(let transaction) = update else { continue }
                await transaction.finish()
                self?.postResult(productId: transaction.productID, status: "success", error: nil)
                await self?.postOwned()
            }
        }
    }

    deinit { updatesTask?.cancel() }

    // MARK: - JS -> native

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "storekit",
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }
        switch action {
        case "products":
            let ids = body["productIds"] as? [String] ?? []
            Task { await self.loadProducts(ids: ids) }
        case "buy":
            if let id = body["productId"] as? String {
                Task { await self.buy(productId: id) }
            }
        case "restore":
            Task { await self.restore() }
        case "owned":
            Task { await self.postOwned() }
        default:
            break
        }
    }

    // MARK: - StoreKit work

    private func loadProducts(ids: [String]) async {
        guard !ids.isEmpty else { return }
        do {
            let fetched = try await Product.products(for: ids)
            for product in fetched { products[product.id] = product }
            let payload: [[String: String]] = fetched.map {
                ["id": $0.id,
                 "displayPrice": $0.displayPrice,
                 "displayName": $0.displayName,
                 "description": $0.description]
            }
            if let json = jsonString(payload) {
                callJS("window.__storekitProducts && window.__storekitProducts(\(json));")
            }
        } catch {
            // No payload: the game keeps its listed USD prices as the
            // display fallback and BUY still works per-product below.
        }
    }

    private func buy(productId: String) async {
        let product: Product?
        if let cached = products[productId] {
            product = cached
        } else {
            product = try? await Product.products(for: [productId]).first
            if let found = product { products[productId] = found }
        }
        guard let product else {
            postResult(productId: productId, status: "failed",
                       error: "This item is not available from the App Store yet.")
            return
        }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    postResult(productId: productId, status: "success", error: nil)
                    await postOwned()
                case .unverified(_, let error):
                    postResult(productId: productId, status: "failed",
                               error: "Apple could not verify that purchase (\(error.localizedDescription)).")
                }
            case .userCancelled:
                postResult(productId: productId, status: "cancelled", error: nil)
            case .pending:
                // Ask to Buy / SCA: approval arrives later through
                // Transaction.updates, which posts the success then.
                postResult(productId: productId, status: "deferred", error: nil)
            @unknown default:
                postResult(productId: productId, status: "failed",
                           error: "The App Store returned an unknown result.")
            }
        } catch {
            postResult(productId: productId, status: "failed", error: error.localizedDescription)
        }
    }

    private func restore() async {
        // AppStore.sync() throws if the user cancels the Apple ID
        // sign-in prompt; entitlements are still reported afterwards
        // so the game can settle its state either way.
        try? await AppStore.sync()
        await postOwned()
    }

    private func postOwned() async {
        var owned: [String] = []
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement,
               transaction.revocationDate == nil {
                owned.append(transaction.productID)
            }
        }
        if let json = jsonString(owned) {
            callJS("window.__storekitOwned && window.__storekitOwned(\(json));")
        }
    }

    // MARK: - Native -> JS plumbing

    private func postResult(productId: String, status: String, error: String?) {
        let errorJS = error.map { jsonString($0) ?? "\"\"" } ?? "null"
        callJS("window.__storekitResult && window.__storekitResult(\(jsonString(productId) ?? "\"\""), \(jsonString(status) ?? "\"\""), \(errorJS));")
    }

    /// JSON-serialize a value for safe embedding in a JS call. The
    /// product IDs and messages embedded this way are data produced
    /// here or by StoreKit — never raw strings from the page.
    private func jsonString(_ value: Any) -> String? {
        guard JSONSerialization.isValidJSONObject([value]),
              let data = try? JSONSerialization.data(withJSONObject: [value]),
              let text = String(data: data, encoding: .utf8),
              text.count >= 2 else { return nil }
        return String(text.dropFirst().dropLast())
    }

    private func callJS(_ js: String) {
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }
}
