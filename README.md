# WIDTH Identity Verification Flutter Plugin

Version: `1.0.5-platform` (iOS SDK `1.0.18-platform` / Android SDK `1.0.19-platform`)

**Staging build.** It only talks to the WIDTH Staging environment: use it with
your Staging credentials and never ship it.

A drop-in Flutter plugin for the WIDTH identity verification flow (KYC/KYB).
You add one dependency and call one entry point; the native SDK presents the
full capture / liveness / review UI full-screen and returns a single result.

## Requirements

- Flutter 3.10 or later
- iOS 16.0+ deployment target, Xcode 16+, CocoaPods
- Android minSdk 26 (Android 8.0), compileSdk 36, Android Gradle Plugin
  8.9.1+, Kotlin 2.2+, plus two app-module settings (see [Android](#android))

Flutter 3.10 is the minimum for the plugin's Dart side. On Android, your
project must also be on the AGP and Kotlin versions above, whatever its Flutter
version. This release was verified with Flutter 3.44 (AGP 9.0.1, Kotlin 2.3.20).

## Installation

The plugin is distributed from WIDTH's Git repository on GitHub. Add it to
your `pubspec.yaml`:

```yaml
dependencies:
  flutter_width_identity_sdk_plugin:
    git:
      url: https://github.com/width-com/WidthIdentity-Flutter.git
      ref: 1.0.5
```

Then `flutter pub get`.

### iOS

The native `WidthIdentity` pod is published to WIDTH's Specs repo.
Declare both sources at the top of `ios/Podfile`, and set the platform:

```ruby
source 'https://github.com/width-com/Specs.git'
source 'https://cdn.cocoapods.org/'   # default trunk, for any public pods

platform :ios, '16.0'
```

Then `cd ios && pod install`.

### Android

Set `minSdk = 26` in `android/app/build.gradle.kts` (or `android/app/build.gradle`
if your project uses Groovy). The plugin registers the WIDTH
Maven repository, the vendor OCR repositories (Veriff, Regula), and the native
dependency automatically.

The native SDK is compiled with Kotlin 2.3, so your app's Kotlin Gradle plugin
must be 2.2 or later (the plugin's Kotlin is compiled with your app's), and the
Android Gradle Plugin 8.9.1 or later.

Two settings are required on **your app module** — neither involves your source
code:

```kotlin
// android/app/build.gradle.kts
android {
    compileOptions {
        isCoreLibraryDesugaringEnabled = true
    }
    androidResources {
        noCompress += listOf("task", "onnx", "tflite")  // on-device models
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
```

The same settings in Groovy:

```groovy
// android/app/build.gradle
android {
    compileOptions {
        coreLibraryDesugaringEnabled = true
    }
    androidResources {
        noCompress 'task', 'onnx', 'tflite'  // on-device models
    }
}

dependencies {
    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.5'
}
```

- **Desugaring:** the liveness engine's Amplify AARs declare "requires core
  library desugaring" in their metadata, and AGP enforces that on the app module
  regardless of your `minSdk`; without it the build fails outright.
- **`noCompress`:** the SDK's on-device face models are memory-mapped at runtime
  and must be stored uncompressed in the APK. A library cannot set this for your
  app, so the app declares it.

```properties
# android/gradle.properties — AGP 9 only
android.uniquePackageNames=false
```

On AGP 9 the manifest merger validates library namespace uniqueness, and two
artifacts the liveness engine pulls in transitively
(`com.google.ai.edge.litert:litert-support` and `litert-support-api`) declare
the same namespace `org.tensorflow.lite.support` — an upstream packaging bug.
Without the flag the build fails with `Validation failed, exiting`.

If your project enforces `RepositoriesMode.FAIL_ON_PROJECT_REPOS`, declare the
repositories in `android/settings.gradle.kts` instead:

```kotlin
dependencyResolutionManagement {
    repositories {
        maven { url = uri("https://maven.width.com/repository/sdk-releases/") }
        google()
        mavenCentral()
        maven {
            url = uri("https://cdn.veriff.me/android/")
            content { includeGroup("com.veriff") }
        }
        maven {
            url = uri("https://maven-master.regulaforensics.com/RegulaDocumentReader/")
            content { includeGroupByRegex("com\\.regula.*") }
        }
    }
}
```

### Staging environment

Each release also has a build for the WIDTH Staging environment, published as
`1.0.5-platform`. It only talks to Staging: use it with your Staging credentials
and never ship it.

An app holds one version of the plugin, so use the Staging build while you test
and switch back to the Production line before you ship:

```yaml
dependencies:
  flutter_width_identity_sdk_plugin:
    git:
      url: https://github.com/width-com/WidthIdentity-Flutter.git
      ref: 1.0.5-platform
```

Then `flutter pub get`, and on iOS `cd ios && pod update WidthIdentity` — the
`Podfile.lock` still holds the other build. Do the same when you switch back.

The Staging build registers its own Maven repository. If your project enforces
`RepositoriesMode.FAIL_ON_PROJECT_REPOS`, add it in `android/settings.gradle.kts`
next to the repositories above:

```kotlin
maven { url = uri("https://maven.width.com/repository/sdk-platform/") }
```

## Permissions

iOS — add to `ios/Runner/Info.plist`:

```xml
<!-- Required: document capture and liveness. -->
<key>NSCameraUsageDescription</key>
<string>Used to capture identity documents and complete the liveness check.</string>
<!-- Required: the document verification provider records background audio
     (anti-fraud) — the app crashes at runtime without this key. -->
<key>NSMicrophoneUsageDescription</key>
<string>Used by the document verification provider during video capture.</string>
<!-- Required by App Store ingestion; never requested at runtime (a linked but
     unreachable API inside the AWS liveness component). -->
<key>NSSpeechRecognitionUsageDescription</key>
<string>This app does not request speech recognition.</string>
```

No photo library key is needed — images are picked with the system photo picker.

Android — the SDK's manifest merges its permissions automatically, and the SDK
requests `CAMERA` / `RECORD_AUDIO` itself inside its own Activity. Because they
end up in your app, list them in your Google Play Data Safety form: `CAMERA`,
`RECORD_AUDIO`, `INTERNET`, `ACCESS_NETWORK_STATE`, `NFC`, `WAKE_LOCK`,
`VIBRATE`, `FLASHLIGHT`, `ACCESS_COARSE_LOCATION` (never requested; used only if
your app already holds it), `DETECT_SCREEN_RECORDING` (Android 15+),
`READ_BASIC_PHONE_STATE` (Android 13+).

No storage permission is needed — images are picked with the system photo picker.

The SDK also merges a `<queries>` list of common remote-control and app-cloning
apps, used only to check whether one is installed. To leave one out, remove it
in `android/app/src/main/AndroidManifest.xml` — declare the `tools` namespace on
`<manifest>`, and add the entry to the `<queries>` element the Flutter template
already has:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">
    <queries>
        <package android:name="com.oray.sunlogin" tools:node="remove" />
    </queries>
</manifest>
```

## Launch the verification flow

```dart
import 'package:flutter_width_identity_sdk_plugin/flutter_width_identity_sdk_plugin.dart';

final sdk = WIDTHMobileSDK.init(sdkToken)
    .withCredentials(domain: domain) // see below
    .withApplicant(customerId: 'C_abc123')
    .withEventType(WIDTHEventType.kyc)               // optional; omit → user picks KYC/KYB in-SDK
    .withForcedDayNightMode(WIDTHDayNightMode.night) // optional; omit → follows system
    .withLanguage(WIDTHLanguage.zh)                  // optional; omit → English (never the device locale)
    .withHandlers(
      onStatusChanged: (newStatus, prevStatus) { /* terminal status change */ },
      verificationHandler: (isApproved) { /* final approve / reject only */ },
    )
    .build();

final result = await sdk.launch(); // resolves when the native flow closes

switch (result.status) {
  case WIDTHStatus.approved:        // final decision: approved
  case WIDTHStatus.finallyRejected: // final decision: rejected
  case WIDTHStatus.pending:         // under manual review
  case WIDTHStatus.incomplete:      // mid-flow exit / waiting; resumable
  case WIDTHStatus.cancelled:       // discarded; not resumable
  case WIDTHStatus.failed:          // see result.exception
}
```

Your server gets `sdkToken` and your domains from WIDTH with your API credentials: pass
`sdkToken` as issued, and as `domain` the `id` of the domain to verify in (usually the
one with code `DEFAULT`).

`customerId` (your user's ID) is the only required applicant field. The next
launch for the same customer resumes their unfinished verification.

## Launch options (optional)

| Builder call | Default | Use |
|---|---|---|
| `withEventType(...)` | the user picks | `kyc` / `kyb` start that flow directly; `custom` needs `withWorkflowId` |
| `withWorkflowId(id)` | — | Start one specific published workflow (below) |
| `withLanguage(...)` | English | `en` / `zh` (see [UI language](#ui-language-optional)) |
| `withForcedDayNightMode(...)` | follows the system | `day` / `night` |
| `withCustomFields({...})` | — | Values for the **Custom Fields** of the workflow's Flow Event node (below) |
| `withEventFields({...})` | — | Values for the **Fields** declared on the event, and the customer's `email` / `phone` (below) |
| `withShareToken(token)` | — | A Reusable KYC share token received from a partner (below) |

Invalid input never throws: `launch()` resolves with `failed` and code
`W-INIT-101`, the message naming the problem.

Length limits: `customerId` 128 characters, `workflowId` 64 (no spaces),
`shareToken` 256; in `withEventFields`, `email` 254 and `phone` 64.

**`withCustomFields` / `withEventFields`**

```dart
.withCustomFields({'amount': '50000', 'currency': 'USDT', 'vip': true})
.withEventFields({'email': 'user@example.com', 'phone': '+6581234567', 'riskLevel': 'HIGH'})
```

- The customer's email and phone, if you have them, go in `withEventFields` as
  `email` / `phone` (strings). Both are optional. Each `customerId` is bound to
  the first email it is launched with, and an email to one `customerId`; a
  launch that breaks this fails with `W-INIT-411`.
- Values: `String`, finite numbers, `bool`, `null`, and lists / maps (with
  `String` keys) of those — at most 16 levels deep and 16,384 characters as
  JSON. Send money and other exact decimals as strings.
- `withCustomFields` keys: letters, digits and `_`, not starting with a digit.
  Keys not declared on the Flow Event node are ignored.
- `withEventFields` keys: the field names declared on the event (`applicant.type`
  is a nested map: `{'applicant': {'type': 'VIP'}}`). A missing required field or
  a value of the wrong type makes the launch fail. Don't use `requestNo`,
  `schedulerTaskId`, `sourceWorkflowInstanceId`, `globalContext`, `headers`,
  `tenantId`, `domainId`, `source`, `customerType` or `userId`.
- Both are sent only when a new verification starts; a resumed one keeps its
  original values. They come from the device, so values your risk rules must
  trust should come from your server.

**`withWorkflowId`** — for an event with several published workflows, e.g. a
custom event with basic and advanced levels. Get the id with
`workflow.custom.list` from your server, and set `withEventType` with it
(`WIDTHEventType.custom` for a custom event):

```dart
.withEventType(WIDTHEventType.custom)
.withWorkflowId('6b10dad5…')
```

The event is available on a platform only while the workflow created most
recently under it is published with that platform ticked; otherwise the launch
fails with `W-INIT-413`.

**`withShareToken`** — if a partner shared a customer's verified profile with
you, pass the token you received. When the workflow has a Reusable Identity /
Reusable Width ID step, the SDK asks the customer whether to reuse it.

## Event logging (optional)

`onEvent` receives SDK lifecycle events (INFO / WARN / ERROR) for your own
pipeline (Crashlytics, DataDog, etc.); PII is redacted before the callback
fires.

```dart
.withHandlers(
  onEvent: (event) {
    // event.level / event.tag / event.message
  },
)
```

## UI language (optional)

`withLanguage(WIDTHLanguage.zh)` switches the flow to Simplified Chinese (SDK
copy plus the backend's `{en, zh}` dynamic content). Omitting it keeps English —
the native SDKs never follow the device locale, so existing integrations are
unaffected.

The bundled third-party capture screens have their own limits: the document-scan
provider shows Chinese only when the device is online and the tenant integration
enables it (English otherwise), and the document reader supports Simplified
Chinese only.

## Results

`launch()` always resolves; it never throws for SDK-level failures.

| `result.status` | When |
|---|---|
| `approved` | Server approved |
| `finallyRejected` | Server rejected |
| `pending` | Submission is under manual review out-of-band |
| `incomplete` | User exited mid-flow or decision still pending; resumable with the same `customerId` |
| `cancelled` | User explicitly discarded the verification; **not resumable** |
| `failed` | The verification could not start or finish; see `result.exception` and the codes below |

`result.exception` (`WIDTHException`) when `failed`: `type` is one of
`initialization`, `network`, `api`, `permission`, `workflow`, `unknown` — with
the original `code` (e.g. `W-LIV-499`) and `message` preserved.
`result.executionId` identifies the run for support.

`failed` codes to know:

- `W-INIT-101` — invalid launch input; `message` says which.
- `W-WF-104` / `W-WF-105` / `W-WF-106` — the server ended the verification (a
  step failed, it timed out, or it was cancelled elsewhere). `message` ends with
  the server's reason when it gave one (e.g. a credit quota that ran out);
  otherwise look up the `executionId` on the platform. The next launch starts a
  new verification. Not a rejection of the user.
- `W-WF-201` — the workflow reached a step this SDK version can't show; `message`
  names it. The verification stays open, so the next launch shows the same error
  until the workflow is changed or the plugin upgraded; cancel verifications
  already stuck there on the server side.
- `W-RISK-102` — the SDK could not connect in time. If the network is fine, the
  `sdkToken` is usually from another environment: Production credentials go with
  the regular build, Staging credentials with the `-platform` build.

## Public API

| Symbol | Purpose |
|---|---|
| `WIDTHMobileSDK.init(accessToken)` | Entry point, returns the builder |
| `WIDTHMobileSDKBuilder` | `withCredentials` / `withApplicant` / `withEventType` / `withWorkflowId` / `withForcedDayNightMode` / `withLanguage` / `withCustomFields` / `withEventFields` / `withShareToken` / `withHandlers` / `build()` |
| `WIDTHMobileSDK.launch()` | Presents the flow; resolves with the result |
| `WIDTHMobileSDKResult` | `status` / `success` / `exception` / `executionId` |
| `WIDTHStatus` / `WIDTHException` / `WIDTHExceptionType` | Status / error |
| `WIDTHSDKEvent` / `WIDTHLogLevel` | Event log |
| `WIDTHEventType` | Optional flow pre-selection (`kyc` / `kyb` / `custom`) |
| `WIDTHDayNightMode` | Forced theme |
| `WIDTHLanguage` | Optional UI language (`en` default / `zh`) |

## Upgrading

Bump the `ref` tag in `pubspec.yaml`, run `flutter pub get`, and on iOS
`cd ios && pod update WidthIdentity`. Each plugin release pins the native SDK
versions it was verified against; do not override the native dependencies
manually.

**1.0.4:** `withApplicant` no longer takes `email`. If you have it, pass it in
`withEventFields` as `'email'` (and a phone number as `'phone'`).

## Notes

- iOS and Android only (no web / desktop).

## Support

For integration questions, contact long@width.com.

---

© 2014 - 2026 WIDTH Pte. Ltd. All rights reserved. Proprietary and confidential.
