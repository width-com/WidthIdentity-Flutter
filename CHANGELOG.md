# 1.0.2

- Bump native SDKs to the **production** builds: iOS `1.0.11`, Android
  `com.width.identity:sdk-activity` `1.0.11`. The native SDKs are
  single-environment; these are the first published builds that talk to WIDTH
  production, so the `domain` / `accessToken` you pass must be production
  credentials (another environment's token fails security init with
  `W-RISK-102`).
- **Breaking:** `withCredentials(...)` no longer takes `appId` / `apiKey` — pass
  only `domain`. The tenant `appId` / `apiKey` are now encoded inside the
  `accessToken` (RiskSec `sdkToken`) and decrypted on-device by the native SDKs.
  Migrate by deleting the `appId:` / `apiKey:` arguments from every
  `withCredentials(...)` call.
- Add optional `withEventType(WIDTHEventType.kyc | .kyb)` to pre-select the
  verification flow and skip the in-SDK KYC/KYB selection screen; omit to let
  the user pick in-SDK.
- Add optional `withLanguage(WIDTHLanguage.en | .zh)` for the UI language;
  omit to keep English (the native default — never the device locale).
- **New host-app build requirements** from the native SDKs' bundled AWS
  liveness engine, both documented in the README:
  - Android: enable core library desugaring in your app module
    (`isCoreLibraryDesugaringEnabled` + `coreLibraryDesugaring(
    "com.android.tools:desugar_jdk_libs:2.1.5")`), and on AGP 9 set
    `android.uniquePackageNames=false` in `gradle.properties`.
  - iOS: add `NSSpeechRecognitionUsageDescription` to `Info.plist` — required
    by App Store ingestion, never requested at runtime.

# 1.0.1

- Bump the iOS SDK to `1.0.5`, which fixes an iOS 27 freeze on the UIKit
  presentation path (frozen shield animation / unresponsive exit dialog) — the
  plugin now launches the flow directly, dropping the SwiftUI shim workaround.
- iOS public types are now `WIDTH*`-cased SDK-side too (matches the Dart API).

# 1.0.0

Initial release.

- Sumsub-shaped Dart API (`WIDTHMobileSDK.init(accessToken)` builder, awaitable
  `launch()` that resolves when the native flow closes).
- Full-screen native verification flow on both platforms (WidthIdentity iOS
  SDK ~> 1.0 — currently 1.0.4, Width Android SDK
  `com.width.identity:sdk-activity` 1.0.2).
- Terminal status / exception taxonomy aligned with the native SDKs
  (6 statuses, 6 error buckets, original `W-XX-NNN` codes preserved).
- Optional handlers: `onStatusChanged`, `onEvent` (lifecycle log stream,
  PII redacted), `verificationHandler` (final decision).
- Forced day/night theme via `withForcedDayNightMode`.
