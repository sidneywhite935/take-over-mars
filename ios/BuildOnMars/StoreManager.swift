import Foundation
import StoreKit

/// Take Over Mars — subscription state for the paywall gate (v10).
///
/// One auto-renewable monthly product, sold by Apple through the
/// App Store. The app itself never sees a payment detail: StoreKit
/// reports only whether this Apple ID currently holds an active
/// entitlement for the product, and that one fact is what the game's
/// subscription gate reads (see WebView.swift's Coordinator, which
/// pushes it into `window.MarsStore.receiveState(...)`).
///
/// Sidney's ruling (Dec 22, 2026): the app becomes a free download;
/// the player gets the opening and 30 seconds of play after the Mars
/// landing free, then this subscription ($2.99/month) is required to
/// keep playing. A lapsed subscriber keeps their save but cannot
/// advance — the game enforces that from this one entitlement flag.
///
/// This mirrors The Gambler's build-15 StoreManager (same account,
/// same proven pattern). It deliberately does NOT merge with the
/// shop's StoreKitBridge: the shop's 13 non-consumables are permanent
/// purchases whose IDs the game persists locally, while a
/// subscription is a live entitlement that must be re-read from
/// Apple every time — never cached as "owned".
final class StoreManager: ObservableObject {

    /// The one subscription product. Must match the product created
    /// in App Store Connect exactly.
    static let productID = "com.sidneywhite.takeovermars.premium.monthly"

    /// Fallback price text until the real product loads from Apple
    /// (the reference price Sidney set: $2.99/month).
    static let referencePrice = "$2.99"

    @Published private(set) var isSubscribed = false
    @Published private(set) var product: Product?

    /// Set by the WebView coordinator; fired whenever anything the
    /// paywall shows may have changed (entitlement, product, price).
    var onStateChange: (() -> Void)?

    private var updatesTask: Task<Void, Never>?

    init() {
        updatesTask = listenForTransactions()
        Task {
            await loadProduct()
            await refreshEntitlements()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    var displayPrice: String { product?.displayPrice ?? Self.referencePrice }
    var productAvailable: Bool { product != nil }

    // MARK: - Product

    func loadProduct() async {
        do {
            let products = try await Product.products(for: [Self.productID])
            product = products.first
        } catch {
            product = nil
        }
        onStateChange?()
    }

    // MARK: - Entitlement

    /// Recompute `isSubscribed` from the entitlements Apple reports
    /// for this device/Apple ID right now. A revoked (refunded)
    /// transaction does not count.
    func refreshEntitlements() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                active = true
            }
        }
        isSubscribed = active
        onStateChange?()
    }

    // MARK: - Purchase / restore

    enum PurchaseOutcome {
        case success
        case pending    // e.g. Ask to Buy — unlocks when Apple confirms
        case cancelled  // user backed out, or the transaction did not verify
        case unavailable
    }

    func purchase() async -> PurchaseOutcome {
        if product == nil { await loadProduct() }
        guard let product else { return .unavailable }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    return .cancelled
                }
                await transaction.finish()
                await refreshEntitlements()
                return isSubscribed ? .success : .cancelled
            case .pending:
                return .pending
            case .userCancelled:
                return .cancelled
            @unknown default:
                return .cancelled
            }
        } catch {
            return .unavailable
        }
    }

    /// Restore Purchases: re-syncs this Apple ID's App Store
    /// receipts, then re-reads entitlements. Returns whether an
    /// active subscription was found.
    func restore() async -> Bool {
        try? await AppStore.sync()
        await refreshEntitlements()
        return isSubscribed
    }

    // MARK: - Transaction updates (renewals, refunds, family sharing)

    private func listenForTransactions() -> Task<Void, Never> {
        Task(priority: .background) { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result,
                   transaction.productID == Self.productID {
                    await transaction.finish()
                    await self.refreshEntitlements()
                }
            }
        }
    }

    // MARK: - State for the web layer

    /// The exact dictionary the subscription gate in Web/index.html
    /// consumes through `MarsStore.receiveState(...)`.
    func stateForWeb(statusMessage: String? = nil) -> [String: Any] {
        var state: [String: Any] = [
            "subscribed": isSubscribed,
            "price": displayPrice,
            "productAvailable": productAvailable,
            "productID": Self.productID,
        ]
        if let statusMessage { state["message"] = statusMessage }
        return state
    }
}
