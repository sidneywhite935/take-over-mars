import SwiftUI

/// Take Over Mars — app entry point.
///
/// The whole game is the self-contained web build in `Web/index.html`
/// (the same file as `preview/index.html`), shown full-screen in a
/// WKWebView by `ContentView`. Single-player, fully offline gameplay:
/// no server, no ads, no tracking. In-app purchases (the premium
/// shop) run through StoreKit: the game posts buy/restore requests
/// to the native `StoreKitBridge` and unlocks an item only on a
/// confirmed purchase. Where no bridge exists (the plain web
/// preview), the game's shop honestly reports purchases as off.
@main
struct BuildOnMarsApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
