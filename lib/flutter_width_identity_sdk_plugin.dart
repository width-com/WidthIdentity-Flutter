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

/// Terminal status of a verification run. Mirrors the native `WidthStatus` /
/// `WIDTHStatus` enum on both platforms.
enum WidthStatus {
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

/// Error bucket of a failed run. Mirrors the native `WidthException` /
/// `WIDTHException` taxonomy; the original `W-XX-NNN` code is preserved in
/// [WidthException.code].
enum WidthExceptionType {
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

/// Forced day/night theme. Mirrors the native `WidthDayNightMode`. Not
/// setting it follows the system (there is intentionally no `system` value).
enum WidthDayNightMode { day, night }

/// Severity of an SDK lifecycle event. Mirrors the native `SdkLogLevel`.
enum WidthLogLevel { info, warn, error }

/// Failure detail of a run that ended with [WidthStatus.failed].
class WidthException {
  const WidthException({
    required this.type,
    required this.code,
    required this.message,
  });

  final WidthExceptionType type;

  /// The original Width error code (e.g. `"W-LIV-499"`) — useful for support.
  final String code;
  final String message;

  @override
  String toString() => 'WidthException(${type.name}, $code, $message)';
}

/// An SDK lifecycle log event (INFO / WARN / ERROR; PII redacted by the
/// native SDK before it reaches this callback).
class WidthSDKEvent {
  const WidthSDKEvent({
    required this.level,
    required this.tag,
    required this.message,
    this.error,
  });

  final WidthLogLevel level;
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

  final WidthStatus status;

  /// Set when [status] is [WidthStatus.failed].
  final WidthException? exception;

  /// The server execution id for the run, when one was created.
  final String? executionId;

  /// Convenience: the run ended with a final approval.
  bool get success => status == WidthStatus.approved;

  @override
  String toString() =>
      'WIDTHMobileSDKResult(status: ${status.name}'
      '${exception != null ? ', exception: $exception' : ''}'
      '${executionId != null ? ', executionId: $executionId' : ''})';
}

/// Fires when the flow reaches its terminal status. `prevStatus` is the
/// status before the run (initially [WidthStatus.incomplete]). Width does not
/// surface a continuous intermediate state stream — only the terminal change.
typedef WidthStatusChangedHandler = void Function(
    WidthStatus newStatus, WidthStatus prevStatus);

/// Forwards the SDK lifecycle log (INFO / WARN / ERROR; PII redacted).
typedef WidthEventHandler = void Function(WidthSDKEvent event);

/// Fires once when a **final** decision is produced: `true` = approved,
/// `false` = finally rejected. Not called for under-review / mid-flow exit.
typedef WidthVerificationHandler = void Function(bool isApproved);

/// The Sumsub-shaped SDK handle. Obtain a builder with [WIDTHMobileSDK.init],
/// configure it, [WIDTHMobileSDKBuilder.build] it, then await [launch].
class WIDTHMobileSDK {
  WIDTHMobileSDK._({
    required Map<String, dynamic> launchArgs,
    WidthStatusChangedHandler? onStatusChanged,
    WidthEventHandler? onEvent,
    WidthVerificationHandler? verificationHandler,
  })  : _launchArgs = launchArgs,
        _onStatusChanged = onStatusChanged,
        _onEvent = onEvent,
        _verificationHandler = verificationHandler;

  /// Mirrors `WIDTHMobileSDK(accessToken:)` / `Builder().withAccessToken()`.
  /// `accessToken` carries the Width SDK token (RiskSec `sdkToken`).
  static WIDTHMobileSDKBuilder init(String accessToken) =>
      WIDTHMobileSDKBuilder._(accessToken);

  final Map<String, dynamic> _launchArgs;
  final WidthStatusChangedHandler? _onStatusChanged;
  final WidthEventHandler? _onEvent;
  final WidthVerificationHandler? _verificationHandler;

  WidthStatus _status = WidthStatus.incomplete;
  WidthException? _failReason;
  String? _executionId;
  bool _inFlight = false;

  /// Current status. Set when the flow terminates; starts as
  /// [WidthStatus.incomplete].
  WidthStatus get status => _status;

  /// Set when [status] is [WidthStatus.failed].
  WidthException? get failReason => _failReason;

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
        status: WidthStatus.failed,
        exception: WidthException(
          type: WidthExceptionType.initialization,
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
      case WidthStatus.approved:
        _verificationHandler?.call(true);
      case WidthStatus.finallyRejected:
        _verificationHandler?.call(false);
      default:
        break;
    }
    return result;
  }

  static WIDTHMobileSDKResult _parseResult(Map<String, dynamic> raw) {
    final status = WidthStatus.values.asNameMap()[raw['status']] ??
        WidthStatus.failed;
    WidthException? exception;
    if (status == WidthStatus.failed) {
      exception = WidthException(
        type: WidthExceptionType.values.asNameMap()[raw['errorType']] ??
            WidthExceptionType.unknown,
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
        _onEvent?.call(WidthSDKEvent(
          level: WidthLogLevel.values.asNameMap()[args['level']] ??
              WidthLogLevel.info,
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
  String? _appId;
  String? _apiKey;
  String? _domain;
  String? _customerId;
  String? _email;
  WidthDayNightMode? _dayNightMode;
  WidthStatusChangedHandler? _onStatusChanged;
  WidthEventHandler? _onEvent;
  WidthVerificationHandler? _verificationHandler;

  /// Tenant credentials. Mirrors `withCredentials(appId, apiKey, domain)`.
  WIDTHMobileSDKBuilder withCredentials({
    required String appId,
    required String apiKey,
    required String domain,
  }) {
    _appId = appId;
    _apiKey = apiKey;
    _domain = domain;
    return this;
  }

  /// The end user being verified. Both fields are required and must be
  /// non-blank. Mirrors `withApplicant(customerId, email)`.
  WIDTHMobileSDKBuilder withApplicant({
    required String customerId,
    required String email,
  }) {
    _customerId = customerId;
    _email = email;
    return this;
  }

  /// Forces day/night theme. **Not calling it follows the system.**
  /// Mirrors `withForcedDayNightMode`.
  WIDTHMobileSDKBuilder withForcedDayNightMode(WidthDayNightMode mode) {
    _dayNightMode = mode;
    return this;
  }

  /// Registers handlers. All optional:
  /// - [onStatusChanged] — terminal status change (see
  ///   [WidthStatusChangedHandler]).
  /// - [onEvent] — SDK lifecycle log stream (INFO / WARN / ERROR).
  /// - [verificationHandler] — final approve / reject decision only.
  WIDTHMobileSDKBuilder withHandlers({
    WidthStatusChangedHandler? onStatusChanged,
    WidthEventHandler? onEvent,
    WidthVerificationHandler? verificationHandler,
  }) {
    _onStatusChanged = onStatusChanged;
    _onEvent = onEvent;
    _verificationHandler = verificationHandler;
    return this;
  }

  /// Validates that required fields were provided and returns a
  /// ready-to-launch [WIDTHMobileSDK]. Blank values are still validated by
  /// the native SDK and surface as a [WidthStatus.failed] result with code
  /// `W-INIT-101`.
  WIDTHMobileSDK build() {
    if (_appId == null || _apiKey == null || _domain == null) {
      throw StateError('withCredentials(...) must be called before build()');
    }
    if (_customerId == null || _email == null) {
      throw StateError('withApplicant(...) must be called before build()');
    }
    return WIDTHMobileSDK._(
      launchArgs: <String, dynamic>{
        'accessToken': _accessToken,
        'appId': _appId,
        'apiKey': _apiKey,
        'domain': _domain,
        'customerId': _customerId,
        'email': _email,
        'dayNightMode': _dayNightMode?.name,
        'hasOnEvent': _onEvent != null,
      },
      onStatusChanged: _onStatusChanged,
      onEvent: _onEvent,
      verificationHandler: _verificationHandler,
    );
  }
}
