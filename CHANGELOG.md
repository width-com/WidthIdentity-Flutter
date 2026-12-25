# 1.0.5

- Bump native SDKs: iOS `1.0.18`, Android `com.width.identity:sdk-activity`
  `1.0.19` (both production builds). No changes to the Dart API or to the
  host-app requirements.
- When the server ends a verification (`W-WF-104` / `W-WF-105` / `W-WF-106`),
  `exception.message` now ends with the server's reason when it gave one, e.g. a
  credit quota that ran out.
- Native changes that come with the bump:
  - Launching KYC / KYB again for a customer who is already under review or
    approved shows that outcome and ends with `pending` / `approved`.
  - Workflows with a Proof of Address step show a processing page while the
    server waits for the results.
  - Business verification: when related parties complete liveness
    asynchronously, the user can submit once every individual has been emailed.
  - Error pages are grouped by who can fix the problem and no longer show the
    server's own wording.
  - Leading / trailing whitespace in the `email` / `phone` event fields is
    removed before they are sent.
- Added 2026-12-25: a Staging build of this release, `1.0.5-platform` (iOS
  `1.0.18-platform`, Android `1.0.19-platform`). It only talks to the WIDTH
  Staging environment: use it with your Staging credentials and never ship it.
  See "Staging environment" in the README.

# 1.0.4

- Bump native SDKs: iOS `1.0.17`, Android `com.width.identity:sdk-activity`
  `1.0.18` (both production builds). A launch now needs only the customer ID,
  so users without an email (phone-only accounts) can be verified.
- **Breaking:** `withApplicant` takes only `customerId`. The customer's email
  and phone are optional: pass them in `withEventFields` as `'email'` /
  `'phone'` (strings; at most 254 and 64 characters). Each `customerId` stays
  bound to the first email it is launched with, and an email to one
  `customerId`; a launch that breaks this fails with `W-INIT-411`.

  ```dart
  // before
  .withApplicant(customerId: id, email: email)
  // after
  .withApplicant(customerId: id)
  .withEventFields({'email': email}) // optional
  ```
- README follows the native integration guides: where `sdkToken` and `domain`
  come from, length limits, `W-RISK-102`, no photo library key or storage
  permission needed, the app-module settings in Groovy, and how to leave an
  app out of the SDK's `<queries>` list.

# 1.0.3

- Bump native SDKs: iOS `1.0.16`, Android `com.width.identity:sdk-activity`
  `1.0.17` (both production builds). Pop-up Message workflow steps are now
  supported (they used to end with `W-WF-201`), plus the native fixes since
  1.0.11.
- Add optional launch options, mirroring the native SDKs:
  - `withWorkflowId(id)` — launch one specific published workflow, skipping the
    in-SDK selection screen. Requires `withEventType`.
  - `WIDTHEventType.custom` (`"CUSTOM_EVENT"`) — a custom event; valid only with
    `withWorkflowId`.
  - `withCustomFields({...})` — values for the workflow Flow Event node's Custom
    Fields.
  - `withEventFields({...})` — values for the Fields declared on the event.
  - `withShareToken(token)` — a Reusable KYC share token from a partner.
  Invalid input resolves `launch()` with `failed` / `W-INIT-101`, as before.
- **New Android host-app requirements**, documented in the README:
  - `androidResources { noCompress += listOf("task", "onnx", "tflite") }` in
    your app module — the SDK's face models are memory-mapped and must be stored
    uncompressed.
  - Android Gradle Plugin 8.9.1+ and Kotlin 2.2+ (the native SDK is compiled
    with Kotlin 2.3).
- No breaking changes to the Dart API.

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
