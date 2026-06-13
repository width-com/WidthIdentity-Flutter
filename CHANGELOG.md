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
