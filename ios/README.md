# Take Over Mars — iOS shell

A thin SwiftUI + WKWebView shell. The entire game lives in
`BuildOnMars/Web/index.html` (the same file as the top-level
`preview/index.html` and `src/index.html` — keep all three in sync;
`src/` is the master). The shell adds nothing but the app frame,
the icon, and the launch screen.

- Bundle ID: `com.sidneywhite.takeovermars`
- Display name: **Take Over Mars**
- Price: **$0.99 paid download** (App Store Connect price tier, set on
  the app record — not in code). Sidney's proceeds: $0.84/download
  under the App Store Small Business Program (15% commission).
- In-app purchases: the game's shop is stubbed in this build. Live IAP
  needs (1) the products created in App Store Connect (list in
  `../../BUILD-NOTES.md`) and (2) a StoreKit bridge in this shell
  calling the game's `buyItem()` hook. Both are pre-submission steps.
- No network, no ads, no analytics, no data collection
  (see PrivacyInfo.xcprivacy).
