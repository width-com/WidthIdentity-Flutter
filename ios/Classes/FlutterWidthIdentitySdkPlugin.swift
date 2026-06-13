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
            sdk.credentials = WidthCredentials(
                appId: args["appId"] as? String ?? "",
                apiKey: args["apiKey"] as? String ?? "",
                domain: args["domain"] as? String ?? ""
            )
            sdk.applicant = WidthApplicant(
                customerId: args["customerId"] as? String ?? "",
                email: args["email"] as? String ?? ""
            )
            switch args["dayNightMode"] as? String {
            case "day": sdk.dayNightMode = .day
            case "night": sdk.dayNightMode = .night
            default: break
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

            // The SDK's UIKit path (`sdk.present(from:)`) has a rendering bug:
            // IntroScreen's local state stops updating (X dialog / shield pulse
            // dead) when KycHost sits in the SDK's own hosting controller. The
            // SwiftUI fullScreenCover path works, so present a transparent
            // SwiftUI shim and launch through `.widthMobileSDK` instead.
            let shimHost = UIHostingController(
                rootView: MobileSDKShim(makeSDK: { sdk })
            )
            shimHost.modalPresentationStyle = .overFullScreen
            shimHost.view.backgroundColor = .clear

            sdk.onDidDismiss { [weak self] sdk in
                self?.inFlight = false
                shimHost.presentingViewController?.dismiss(animated: false) {
                    result(Self.serialize(sdk))
                }
            }

            presenter.present(shimHost, animated: false)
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

    private static func wireName(_ status: WidthStatus) -> String {
        switch status {
        case .pending: return "pending"
        case .approved: return "approved"
        case .finallyRejected: return "finallyRejected"
        case .incomplete: return "incomplete"
        case .failed: return "failed"
        case .cancelled: return "cancelled"
        }
    }

    private static func wireName(_ exception: WidthException) -> String {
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

// MARK: - SwiftUI shim around the working fullScreenCover launch path

import SwiftUI

/// Invisible host whose only job is to fire the SDK's SwiftUI launch path
/// (`.widthMobileSDK` → fullScreenCover) immediately on appearance.
@available(iOS 16.0, *)
struct MobileSDKShim: View {
    @State private var isPresented = true
    let makeSDK: () -> WIDTHMobileSDK

    var body: some View {
        Color.clear
            .ignoresSafeArea()
            .widthMobileSDK(isPresented: $isPresented, makeSDK: makeSDK)
    }
}

