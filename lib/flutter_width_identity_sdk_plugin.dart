/// Flutter plugin for the WIDTH Identity Verification SDK (KYC / KYB).
///
/// Mirrors the Sumsub-compatible native entry point (`WIDTHMobileSDK`) exposed
/// by both the WidthIdentity iOS SDK and the Width Android SDK, in the shape
/// familiar from Sumsub's Flutter plugin: a builder, an awaitable
/// [WIDTHMobileSDK.launch] that resolves when the native flow closes, and
/// optional handlers for status changes and SDK lifecycle events.
library;

import 'dart:async';

import 'package:flutter/services.dart';

const MethodChannel _channel =
    MethodChannel('width.com/flutter_width_identity_sdk_plugin');

/// Terminal status of a verification run. Mirrors the native `WIDTHStatus` /
/// `WIDTHStatus` enum on both platforms.
enum WIDTHStatus {
  /// Under review (decision = REVIEW).
  pending,

  /// Final decision: approved.
  approved,

  /// Final decision: rejected.
  finallyRejected,

  /// Flow not finished: user dismissed, or verification is still
  /// pending / resumable. Also the initial state before any run.
  incomplete,

  /// Technical failure — read [WIDTHMobileSDKResult.exception] for details.
  failed,

  /// Execution discarded by the user; not resumable.
  cancelled,
}

/// Error bucket of a failed run. Mirrors the native `WIDTHException` /
/// `WIDTHException` taxonomy; the original `W-XX-NNN` code is preserved in
/// [WIDTHException.code].
enum WIDTHExceptionType {
  /// SDK init / startup config / security module (`W-INIT`, `W-RISK`).
  initialization,

  /// Network transport (`W-NET`).
  network,

  /// Server business error (`W-API`).
  api,

  /// Device permission — camera etc. (`W-PERM`).
  permission,

  /// In-flow error: workflow / liveness / document / form
  /// (`W-WF`, `W-LIV`, `W-OCR`, `W-FORM`).
  workflow,

  /// Uncategorized fallback (`W-INT` or unparseable code).
  unknown,
}

/// Forced day/night theme. Mirrors the native `WIDTHDayNightMode`. Not
/// setting it follows the system (there is intentionally no `system` value).
enum WIDTHDayNightMode { day, night }

/// Optional launch event type. Pre-selects the verification flow and skips the
/// in-SDK KYC/KYB selection screen. Not setting it lets the user pick in-SDK.
/// Mirrors the native veneer `eventType` (`"KYC_EVENT"` / `"KYB_EVENT"` /
/// `"CUSTOM_EVENT"`).
enum WIDTHEventType {
  /// Individual identity verification — maps to `"KYC_EVENT"`.
  kyc,

  /// Business verification — maps to `"KYB_EVENT"`.
  kyb,

  /// A custom event — maps to `"CUSTOM_EVENT"`. Valid only together with
  /// [WIDTHMobileSDKBuilder.withWorkflowId]: one custom event can have several
  /// published workflows, so the type alone cannot say which one to start.
  custom,
}

extension on WIDTHEventType {
  /// The wire value the native SDKs expect for this flow.
  String get wireName => switch (this) {
        WIDTHEventType.kyc => 'KYC_EVENT',
        WIDTHEventType.kyb => 'KYB_EVENT',
        WIDTHEventType.custom => 'CUSTOM_EVENT',
      };
}

/// UI language of the verification flow. Mirrors the native `UILanguage`.
/// Not setting it keeps English — the SDK does not follow the device locale.
///
/// Third-party capture screens have their own limits: the document-scan
/// provider shows Chinese only when the device is online and the tenant
/// integration enables it (English otherwise); the document reader supports
/// Simplified Chinese only.
enum WIDTHLanguage {
  /// English (native default).
  en,

  /// 简体中文 (Simplified Chinese).
  zh,
}

/// Severity of an SDK lifecycle event. Mirrors the native `SdkLogLevel`.
enum WIDTHLogLevel { info, warn, error }

/// Failure detail of a run that ended with [WIDTHStatus.failed].
class WIDTHException {
  const WIDTHException({
    required this.type,
    required this.code,
    required this.message,
  });

  final WIDTHExceptionType type;

  /// The original Width error code (e.g. `"W-LIV-499"`) — useful for support.
  final String code;
  final String message;

  @override
  String toString() => 'WIDTHException(${type.name}, $code, $message)';
}

/// An SDK lifecycle log event (INFO / WARN / ERROR; PII redacted by the
/// native SDK before it reaches this callback).
class WIDTHSDKEvent {
  const WIDTHSDKEvent({
    required this.level,
    required this.tag,
    required this.message,
    this.error,
  });

  final WIDTHLogLevel level;
  final String tag;
  final String message;

  /// String form of the native error attached to the event, if any.
  final String? error;

  @override
  String toString() => '[${level.name}] $tag: $message';
}

/// Terminal outcome of [WIDTHMobileSDK.launch]. Delivered once, when the
/// native UI closes.
class WIDTHMobileSDKResult {
  const WIDTHMobileSDKResult({
    required this.status,
    this.exception,
    this.executionId,
  });

  final WIDTHStatus status;

  /// Set when [status] is [WIDTHStatus.failed].
  final WIDTHException? exception;

  /// The server execution id for the run, when one was created.
  final String? executionId;

  /// Convenience: the run ended with a final approval.
  bool get success => status == WIDTHStatus.approved;

  @override
  String toString() => 'WIDTHMobileSDKResult(status: ${status.name}'
      '${exception != null ? ', exception: $exception' : ''}'
      '${executionId != null ? ', executionId: $executionId' : ''})';
}

/// Fires when the flow reaches its terminal status. `prevStatus` is the
/// status before the run (initially [WIDTHStatus.incomplete]). Width does not
/// surface a continuous intermediate state stream — only the terminal change.
typedef WIDTHStatusChangedHandler = void Function(
    WIDTHStatus newStatus, WIDTHStatus prevStatus);

/// Forwards the SDK lifecycle log (INFO / WARN / ERROR; PII redacted).
typedef WIDTHEventHandler = void Function(WIDTHSDKEvent event);

/// Fires once when a **final** decision is produced: `true` = approved,
/// `false` = finally rejected. Not called for under-review / mid-flow exit.
typedef WIDTHVerificationHandler = void Function(bool isApproved);

/// The Sumsub-shaped SDK handle. Obtain a builder with [WIDTHMobileSDK.init],
/// configure it, [WIDTHMobileSDKBuilder.build] it, then await [launch].
class WIDTHMobileSDK {
  WIDTHMobileSDK._({
    required Map<String, dynamic> launchArgs,
    String? inputError,
    WIDTHStatusChangedHandler? onStatusChanged,
    WIDTHEventHandler? onEvent,
    WIDTHVerificationHandler? verificationHandler,
  })  : _launchArgs = launchArgs,
        _inputError = inputError,
        _onStatusChanged = onStatusChanged,
        _onEvent = onEvent,
        _verificationHandler = verificationHandler;

  /// Mirrors `WIDTHMobileSDK(accessToken:)` / `Builder().withAccessToken()`.
  /// `accessToken` carries the Width SDK token (RiskSec `sdkToken`).
  static WIDTHMobileSDKBuilder init(String accessToken) =>
      WIDTHMobileSDKBuilder._(accessToken);

  final Map<String, dynamic> _launchArgs;

  /// Set when a launch field could not be carried to the native SDK (see
  /// [WIDTHMobileSDKBuilder.withCustomFields]); [launch] then fails the same
  /// way the native SDKs fail invalid input, without opening the flow.
  final String? _inputError;
  final WIDTHStatusChangedHandler? _onStatusChanged;
  final WIDTHEventHandler? _onEvent;
  final WIDTHVerificationHandler? _verificationHandler;

  WIDTHStatus _status = WIDTHStatus.incomplete;
  WIDTHException? _failReason;
  String? _executionId;
  bool _inFlight = false;

  /// Current status. Set when the flow terminates; starts as
  /// [WIDTHStatus.incomplete].
  WIDTHStatus get status => _status;

  /// Set when [status] is [WIDTHStatus.failed].
  WIDTHException? get failReason => _failReason;

  /// The server execution id for the last run, when one was created.
  String? get executionId => _executionId;

  /// Presents the native verification flow full-screen and resolves when it
  /// closes. Mirrors `snsSdk.launch()`: the returned future stays pending for
  /// the whole flow (document capture, liveness, review) and completes with
  /// the terminal [WIDTHMobileSDKResult].
  Future<WIDTHMobileSDKResult> launch() async {
    if (_inFlight) {
      throw StateError('A verification flow is already in progress.');
    }
    final inputError = _inputError;
    if (inputError != null) {
      return _deliver(WIDTHMobileSDKResult(
        status: WIDTHStatus.failed,
        exception: WIDTHException(
          type: WIDTHExceptionType.initialization,
          code: _initInvalidInput,
          message: inputError,
        ),
      ));
    }
    _inFlight = true;
    _channel.setMethodCallHandler(_handleNativeCall);
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
          'launch', _launchArgs);
      return _deliver(_parseResult(raw ?? const {}));
    } on PlatformException catch (e) {
      // Plugin-level guard failures (no activity / already launched) — there
      // was no run, surface them as a failed terminal result.
      return _deliver(WIDTHMobileSDKResult(
        status: WIDTHStatus.failed,
        exception: WIDTHException(
          type: WIDTHExceptionType.initialization,
          code: e.code,
          message: e.message ?? 'launch failed',
        ),
      ));
    } finally {
      _inFlight = false;
      _channel.setMethodCallHandler(null);
    }
  }

  WIDTHMobileSDKResult _deliver(WIDTHMobileSDKResult result) {
    final prev = _status;
    _status = result.status;
    _failReason = result.exception;
    _executionId = result.executionId;

    _onStatusChanged?.call(_status, prev);
    switch (_status) {
      case WIDTHStatus.approved:
        _verificationHandler?.call(true);
      case WIDTHStatus.finallyRejected:
        _verificationHandler?.call(false);
      default:
        break;
    }
    return result;
  }

  static WIDTHMobileSDKResult _parseResult(Map<String, dynamic> raw) {
    final status =
        WIDTHStatus.values.asNameMap()[raw['status']] ?? WIDTHStatus.failed;
    WIDTHException? exception;
    if (status == WIDTHStatus.failed) {
      exception = WIDTHException(
        type: WIDTHExceptionType.values.asNameMap()[raw['errorType']] ??
            WIDTHExceptionType.unknown,
        code: raw['errorCode'] as String? ?? 'W-INT-999',
        message: raw['errorMessage'] as String? ?? 'unknown error',
      );
    }
    return WIDTHMobileSDKResult(
      status: status,
      exception: exception,
      executionId: raw['executionId'] as String?,
    );
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onEvent':
        final args = Map<String, dynamic>.from(call.arguments as Map);
        _onEvent?.call(WIDTHSDKEvent(
          level: WIDTHLogLevel.values.asNameMap()[args['level']] ??
              WIDTHLogLevel.info,
          tag: args['tag'] as String? ?? '',
          message: args['message'] as String? ?? '',
          error: args['error'] as String?,
        ));
    }
    return null;
  }
}

/// Sumsub-shaped builder. Mirrors the native `WIDTHMobileSDK.Builder`.
class WIDTHMobileSDKBuilder {
  WIDTHMobileSDKBuilder._(this._accessToken);

  final String _accessToken;
  String? _domain;
  String? _customerId;
  WIDTHEventType? _eventType;
  String? _workflowId;
  WIDTHDayNightMode? _dayNightMode;
  WIDTHLanguage? _language;
  String? _shareToken;
  Map<String, Object?>? _customFields;
  Map<String, Object?>? _eventFields;
  WIDTHStatusChangedHandler? _onStatusChanged;
  WIDTHEventHandler? _onEvent;
  WIDTHVerificationHandler? _verificationHandler;

  /// Tenant routing domain. Mirrors `withCredentials(domain)`. The tenant
  /// `appId` / `apiKey` are encoded inside the `accessToken` (RiskSec
  /// `sdkToken`) and decrypted on-device — you no longer pass them.
  WIDTHMobileSDKBuilder withCredentials({required String domain}) {
    _domain = domain;
    return this;
  }

  /// The end user being verified. [customerId] is required and must be
  /// non-blank — it is all the SDK needs to start, and the next launch for the
  /// same customer resumes their unfinished verification. The customer's email
  /// and phone are optional: pass them as `'email'` / `'phone'` in
  /// [withEventFields]. Mirrors `withApplicant(customerId)` (Android) /
  /// `WIDTHApplicant(customerId:)` (iOS).
  WIDTHMobileSDKBuilder withApplicant({required String customerId}) {
    _customerId = customerId;
    return this;
  }

  /// Optionally pre-selects the verification flow and skips the in-SDK KYC/KYB
  /// selection screen. **Not calling it lets the user pick in-SDK.**
  /// [WIDTHEventType.custom] is valid only together with [withWorkflowId].
  /// Mirrors the native veneer `eventType` / `withEventType`.
  WIDTHMobileSDKBuilder withEventType(WIDTHEventType eventType) {
    _eventType = eventType;
    return this;
  }

  /// Optionally launches one specific published workflow by id, skipping the
  /// in-SDK selection screen — for an event with several published workflows,
  /// e.g. a custom event with basic and advanced levels. Your server gets a
  /// custom event's workflow ids from `workflow.custom.list`.
  ///
  /// Requires [withEventType], set to the category of the event the workflow
  /// belongs to ([WIDTHEventType.custom] for a custom event). The server bills
  /// the verification by that event type and does not check it against the
  /// workflow. When the customer already has this workflow in progress, the
  /// SDK resumes it. Leading / trailing whitespace is removed; whitespace inside
  /// or more than 64 characters fails the launch with `W-INIT-101`. Mirrors
  /// `withWorkflowId` (Android) / `sdk.workflowId` (iOS).
  WIDTHMobileSDKBuilder withWorkflowId(String workflowId) {
    _workflowId = workflowId;
    return this;
  }

  /// Forces day/night theme. **Not calling it follows the system.**
  /// Mirrors `withForcedDayNightMode`.
  WIDTHMobileSDKBuilder withForcedDayNightMode(WIDTHDayNightMode mode) {
    _dayNightMode = mode;
    return this;
  }

  /// Sets the UI language of the flow. **Not calling it keeps English** — the
  /// native SDKs do not follow the device locale. Mirrors `withLanguage`
  /// (Android) / `sdk.language` (iOS).
  WIDTHMobileSDKBuilder withLanguage(WIDTHLanguage language) {
    _language = language;
    return this;
  }

  /// Optional Reusable KYC share token. If a partner shared a customer's
  /// verified profile with your tenant, pass the token you received; when the
  /// workflow has a Reusable Identity / Reusable Width ID step, the SDK asks the
  /// customer whether to reuse it. Blank launches without one; more than 256
  /// characters fails the launch with `W-INIT-101`. The native SDKs keep the
  /// token in memory only and never log it. Mirrors `withShareToken` (Android)
  /// / `sdk.shareToken` (iOS).
  WIDTHMobileSDKBuilder withShareToken(String shareToken) {
    _shareToken = shareToken;
    return this;
  }

  /// Optional values for the **Custom Fields** declared on the workflow's Flow
  /// Event node, e.g. `{'amount': '50000', 'currency': 'USDT', 'vip': true}`.
  /// Keys not declared there are ignored.
  ///
  /// - Keys: letters, digits and `_`, not starting with a digit.
  /// - Values: `String`, finite `num`, `bool`, `null`, and `List` / `Map` (with
  ///   `String` keys) of those, at most 16 levels deep and 16,384 characters as
  ///   JSON. Send money and other exact decimals as strings.
  /// - Sent only when a new verification starts; a resumed one keeps the values
  ///   it was created with. Values come from the device, so anything your risk
  ///   rules must trust should come from your server.
  ///
  /// The map is copied when [build] runs. Invalid input fails the launch with
  /// `W-INIT-101`, naming the field, never its value. Mirrors
  /// `withCustomFields` (Android) / `sdk.customFields` (iOS).
  WIDTHMobileSDKBuilder withCustomFields(Map<String, Object?> customFields) {
    _customFields = customFields;
    return this;
  }

  /// Optional values for the **Fields declared on the event** your workflow is
  /// bound to — the same fields a server-side API call sends, e.g.
  /// `{'email': 'user@example.com', 'riskLevel': 'HIGH'}`.
  ///
  /// - The customer's email and phone, if you have them, go here as `'email'` /
  ///   `'phone'` (strings, both optional; at most 254 and 64 characters;
  ///   leading / trailing whitespace is removed). The SDK also registers the
  ///   customer with the email: each `customerId` is bound to the first email
  ///   it is launched with, and an email to one `customerId`; a launch that
  ///   breaks this fails with `W-INIT-411`.
  /// - Keys: the event field's name; a dotted name such as `applicant.type` is a
  ///   nested map (`{'applicant': {'type': 'VIP'}}`). Keys cannot be blank or
  ///   contain `.`. Don't use `requestNo`, `schedulerTaskId`,
  ///   `sourceWorkflowInstanceId`, `globalContext`, `headers`, `tenantId`,
  ///   `domainId`, `source`, `customerType` or `userId`.
  /// - Values and size limits: as in [withCustomFields].
  /// - The event's rules apply: a missing required field or a value of the
  ///   wrong type makes the server reject the verification and the launch
  ///   fails. Keys the SDK sends itself keep the SDK's value.
  /// - Sent only when a new verification starts, like [withCustomFields].
  ///
  /// Mirrors `withEventFields` (Android) / `sdk.eventFields` (iOS).
  WIDTHMobileSDKBuilder withEventFields(Map<String, Object?> eventFields) {
    _eventFields = eventFields;
    return this;
  }

  /// Registers handlers. All optional:
  /// - [onStatusChanged] — terminal status change (see
  ///   [WIDTHStatusChangedHandler]).
  /// - [onEvent] — SDK lifecycle log stream (INFO / WARN / ERROR).
  /// - [verificationHandler] — final approve / reject decision only.
  WIDTHMobileSDKBuilder withHandlers({
    WIDTHStatusChangedHandler? onStatusChanged,
    WIDTHEventHandler? onEvent,
    WIDTHVerificationHandler? verificationHandler,
  }) {
    _onStatusChanged = onStatusChanged;
    _onEvent = onEvent;
    _verificationHandler = verificationHandler;
    return this;
  }

  /// Validates that required fields were provided and returns a
  /// ready-to-launch [WIDTHMobileSDK]. Every other rule (blank values, event
  /// type / workflow id combination, field keys and sizes) is validated by the
  /// native SDK and surfaces from [WIDTHMobileSDK.launch] as a
  /// [WIDTHStatus.failed] result with code `W-INIT-101`.
  WIDTHMobileSDK build() {
    if (_domain == null) {
      throw StateError('withCredentials(...) must be called before build()');
    }
    if (_customerId == null) {
      throw StateError('withApplicant(...) must be called before build()');
    }
    Object? customFields;
    Object? eventFields;
    String? inputError;
    try {
      customFields = _launchFields(_customFields, 'customFields');
      eventFields = _launchFields(_eventFields, 'eventFields');
    } on _LaunchFieldError catch (e) {
      inputError = e.message;
    }
    return WIDTHMobileSDK._(
      launchArgs: <String, dynamic>{
        'accessToken': _accessToken,
        'domain': _domain,
        'customerId': _customerId,
        'eventType': _eventType?.wireName,
        'workflowId': _workflowId,
        'dayNightMode': _dayNightMode?.name,
        'language': _language?.name,
        'shareToken': _shareToken,
        'customFields': customFields,
        'eventFields': eventFields,
        'hasOnEvent': _onEvent != null,
      },
      inputError: inputError,
      onStatusChanged: _onStatusChanged,
      onEvent: _onEvent,
      verificationHandler: _verificationHandler,
    );
  }
}

/// The code the native SDKs give invalid launch input.
const String _initInvalidInput = 'W-INIT-101';

/// Nesting cap of a launch-field value — the native SDKs' limit, checked here
/// too so a cyclic map fails cleanly instead of overflowing the stack.
const int _launchFieldsMaxDepth = 16;

class _LaunchFieldError implements Exception {
  const _LaunchFieldError(this.message);
  final String message;
}

/// Copies a launch-field map into the plain JSON-shaped values the platform
/// channel carries the same way to both native SDKs: `null`, `String`, `bool`,
/// `int`, `double`, `List` and `Map<String, …>`. Any other `Iterable` becomes
/// a list. Key rules, finite numbers and the size cap are the native SDKs' to
/// check; this rejects only what the bridge cannot carry, naming the key path
/// (never the value — values may be personal data).
Object? _launchFields(Map<String, Object?>? fields, String label) {
  if (fields == null) return null;
  return <String, Object?>{
    for (final entry in fields.entries)
      entry.key: _launchFieldValue(entry.value, label, entry.key, 1),
  };
}

Object? _launchFieldValue(Object? value, String label, String path, int depth) {
  if (depth > _launchFieldsMaxDepth) {
    throw _LaunchFieldError(
        '$label.$path is nested deeper than $_launchFieldsMaxDepth levels');
  }
  if (value == null || value is String || value is bool || value is num) {
    return value;
  }
  if (value is Map) {
    final copy = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key;
      if (key is! String) {
        throw _LaunchFieldError('$label.$path has a non-string key');
      }
      copy[key] =
          _launchFieldValue(entry.value, label, '$path.$key', depth + 1);
    }
    return copy;
  }
  if (value is Iterable) {
    var i = 0;
    return <Object?>[
      for (final item in value)
        _launchFieldValue(item, label, '$path[${i++}]', depth + 1),
    ];
  }
  throw _LaunchFieldError('$label.$path has unsupported type '
      '${value.runtimeType}; use a string, number, boolean, null, list or map');
}
