import Flutter
import UIKit
import WidthIdentity

/// Bridges the WidthIdentity iOS SDK's Sumsub-compatible entry (`WIDTHMobileSDK`)
/// to Flutter. The Dart-side `launch()` future resolves with the terminal
/// status map when the native flow is dismissed (`onDidDismiss` fires after the
/// terminal result is applied, including the synchronous invalid-input path).
public class FlutterWidthIdentitySdkPlugin: NSObject, FlutterPlugin {

    private static let channelName = "width.com/flutter_width_identity_sdk_plugin"

    private let channel: FlutterMethodChannel
    private var inFlight = false

    private init(channel: FlutterMethodChannel) {
        self.channel = channel
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: channelName,
            binaryMessenger: registrar.messenger()
        )
        let instance = FlutterWidthIdentitySdkPlugin(channel: channel)
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "launch":
            guard #available(iOS 16.0, *) else {
                result([
                    "status": "failed",
                    "errorType": "initialization",
                    "errorCode": "W-INIT-101",
                    "errorMessage": "WidthIdentity requires iOS 16.0 or newer.",
                ] as [String: Any])
                return
            }
            launch(call, result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    @available(iOS 16.0, *)
    private func launch(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard !inFlight else {
            result(FlutterError(
                code: "already_launched",
                message: "A verification flow is already in progress.",
                details: nil
            ))
            return
        }
        let args = call.arguments as? [String: Any] ?? [:]
        let customFields: [String: CustomFieldValue]?
        let eventFields: [String: CustomFieldValue]?
        do {
            customFields = try Self.launchFields(args["customFields"], label: "customFields")
            eventFields = try Self.launchFields(args["eventFields"], label: "eventFields")
        } catch {
            // Same shape the SDK gives invalid input: a failed terminal status,
            // not a channel error.
            result([
                "status": "failed",
                "errorType": "initialization",
                "errorCode": "W-INIT-101",
                "errorMessage": "\(error)",
            ] as [String: Any])
            return
        }
        inFlight = true

        Task { @MainActor in
            guard let presenter = Self.topViewController() else {
                self.inFlight = false
                result(FlutterError(
                    code: "no_view_controller",
                    message: "Could not find a view controller to present from.",
                    details: nil
                ))
                return
            }

            let sdk = WIDTHMobileSDK(accessToken: args["accessToken"] as? String ?? "")
            // The tenant appId / apiKey are encoded inside the accessToken and
            // decrypted on-device; only the domain is set client-side.
            sdk.credentials = WIDTHCredentials(
                domain: args["domain"] as? String ?? ""
            )
            // Only customerId; the customer's email / phone travel in
            // eventFields as "email" / "phone", where the SDK reads them.
            sdk.applicant = WIDTHApplicant(
                customerId: args["customerId"] as? String ?? ""
            )
            // Optional flow pre-selection ("KYC_EVENT" / "KYB_EVENT" /
            // "CUSTOM_EVENT"); nil lets the user pick in-SDK. The SDK checks the
            // eventType / workflowId combination.
            sdk.eventType = args["eventType"] as? String
            sdk.workflowId = args["workflowId"] as? String
            sdk.shareToken = args["shareToken"] as? String
            sdk.customFields = customFields
            sdk.eventFields = eventFields
            switch args["dayNightMode"] as? String {
            case "day": sdk.dayNightMode = .day
            case "night": sdk.dayNightMode = .night
            default: break
            }
            // Optional UI language ("en" / "zh"); omitted keeps English — the
            // native default, which does not follow the device locale.
            if let language = args["language"] as? String {
                sdk.language = UILanguage(rawValue: language)
            }

            if args["hasOnEvent"] as? Bool == true {
                sdk.onEvent { [weak self] _, event in
                    var payload: [String: Any] = [
                        "level": Self.wireName(event.level),
                        "tag": event.tag,
                        "message": event.message,
                    ]
                    if let error = event.error {
                        payload["error"] = "\(error)"
                    }
                    self?.channel.invokeMethod("onEvent", arguments: payload)
                }
            }

            sdk.onDidDismiss { [weak self] sdk in
                self?.inFlight = false
                result(Self.serialize(sdk))
            }

            sdk.present(from: presenter)
        }
    }

    // MARK: - Launch fields

    /// A launch-field value the bridge cannot map to `CustomFieldValue`. Names
    /// the key path, never the value — values may be personal data.
    private struct LaunchFieldError: Error, CustomStringConvertible {
        let description: String
    }

    /// Channel-decoded `customFields` / `eventFields` → `CustomFieldValue`. The
    /// Dart side already reduced them to JSON-shaped values; the SDK validates
    /// keys, finite numbers, depth and size when the flow starts.
    private static func launchFields(_ raw: Any?, label: String) throws -> [String: CustomFieldValue]? {
        guard let raw, !(raw is NSNull) else { return nil }
        guard let map = raw as? [String: Any] else {
            throw LaunchFieldError(description: "\(label) must be a map with string keys")
        }
        var out: [String: CustomFieldValue] = [:]
        for (key, value) in map {
            out[key] = try fieldValue(value, label: label, path: key)
        }
        return out
    }

    private static func fieldValue(_ value: Any, label: String, path: String) throws -> CustomFieldValue {
        switch value {
        case is NSNull:
            return .null
        case let string as String:
            return .string(string)
        case let number as NSNumber:
            // The channel decodes Dart bool, int and double all as NSNumber; the
            // CF type tells them apart (`as? Bool` would also match 0 and 1).
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            if CFNumberIsFloatType(number) { return .double(number.doubleValue) }
            return .int(number.intValue)
        case let array as [Any]:
            return .array(try array.enumerated().map { index, item in
                try fieldValue(item, label: label, path: "\(path)[\(index)]")
            })
        case let map as [String: Any]:
            var out: [String: CustomFieldValue] = [:]
            for (key, item) in map {
                out[key] = try fieldValue(item, label: label, path: "\(path).\(key)")
            }
            return .object(out)
        default:
            throw LaunchFieldError(description:
                "\(label).\(path) has unsupported type \(type(of: value)); "
                + "use a string, number, boolean, null, list or map")
        }
    }

    // MARK: - Serialization

    @available(iOS 16.0, *)
    @MainActor
    private static func serialize(_ sdk: WIDTHMobileSDK) -> [String: Any] {
        var map: [String: Any] = ["status": wireName(sdk.status)]
        if let executionId = sdk.executionId {
            map["executionId"] = executionId
        }
        if let reason = sdk.failReason {
            map["errorType"] = wireName(reason)
            map["errorCode"] = reason.code
            map["errorMessage"] = reason.message
        }
        return map
    }

    private static func wireName(_ status: WIDTHStatus) -> String {
        switch status {
        case .pending: return "pending"
        case .approved: return "approved"
        case .finallyRejected: return "finallyRejected"
        case .incomplete: return "incomplete"
        case .failed: return "failed"
        case .cancelled: return "cancelled"
        }
    }

    private static func wireName(_ exception: WIDTHException) -> String {
        switch exception {
        case .initialization: return "initialization"
        case .network: return "network"
        case .api: return "api"
        case .permission: return "permission"
        case .workflow: return "workflow"
        case .unknown: return "unknown"
        }
    }

    private static func wireName(_ level: SdkLogLevel) -> String {
        switch level {
        case .info: return "info"
        case .warn: return "warn"
        case .error: return "error"
        }
    }

    // MARK: - Presenter lookup

    @MainActor
    private static func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
