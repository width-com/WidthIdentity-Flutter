package com.width.identity.flutter.plugin

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import com.width.identity.activity.CredentialsConfig
import com.width.identity.activity.CustomerConfig
import com.width.identity.activity.SdkLogging
import com.width.identity.activity.ThemeConfig
import com.width.identity.activity.UILanguage
import com.width.identity.activity.VerificationInput
import com.width.identity.activity.WIDTHCompletionResult
import com.width.identity.activity.WIDTHException
import com.width.identity.activity.WIDTHStatus
import com.width.identity.activity.WIDTHVerification
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Bridges the Width Android SDK's Sumsub-compatible entry ([WIDTHVerification] /
 * `WIDTHMobileSDK`) to Flutter.
 *
 * The contract's `createIntent` / `parseResult` are driven manually (a Flutter
 * plugin has no Compose `rememberLauncherForActivityResult`); the Dart-side
 * `launch()` future resolves with the terminal [WIDTHCompletionResult] map when
 * the verification Activity finishes.
 */
class WidthIdentitySdkPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    private companion object {
        const val CHANNEL_NAME = "width.com/flutter_width_identity_sdk_plugin"
        const val REQUEST_CODE = 0x57D1
        // Same code the native façades surface for invalid input.
        const val INIT_INVALID_INPUT = "W-INIT-101"
    }

    private var channel: MethodChannel? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingResult: MethodChannel.Result? = null
    private val contract = WIDTHVerification()
    private val mainHandler = Handler(Looper.getMainLooper())

    // FlutterPlugin

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    // ActivityAware

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = detachActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() = detachActivity()

    private fun detachActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
    }

    // MethodCallHandler

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "launch" -> launch(call, result)
            else -> result.notImplemented()
        }
    }

    private fun launch(call: MethodCall, result: MethodChannel.Result) {
        val activity: Activity = activityBinding?.activity ?: run {
            result.error("no_activity", "Plugin is not attached to an Activity.", null)
            return
        }
        if (pendingResult != null) {
            result.error("already_launched", "A verification flow is already in progress.", null)
            return
        }

        if (call.argument<Boolean>("hasOnEvent") == true) {
            SdkLogging.setLogger { level, tag, message, throwable ->
                val payload = mapOf(
                    "level" to level.name.lowercase(),
                    "tag" to tag,
                    "message" to message,
                    "error" to throwable?.toString(),
                )
                mainHandler.post { channel?.invokeMethod("onEvent", payload) }
            }
        }

        val input = try {
            VerificationInput(
                // The tenant appId / apiKey are encoded inside the sdkToken and
                // decrypted on-device; only the domain is set client-side.
                credentials = CredentialsConfig(
                    domain = call.argument<String>("domain").orEmpty(),
                    sdkToken = call.argument<String>("accessToken").orEmpty(),
                ),
                // Only customerId; the customer's email / phone travel in
                // eventFields as "email" / "phone", where the SDK reads them.
                customer = CustomerConfig(
                    customerId = call.argument<String>("customerId").orEmpty(),
                ),
                theme = ThemeConfig(
                    themeMode = when (call.argument<String>("dayNightMode")) {
                        "day" -> "LIGHT"
                        "night" -> "DARK"
                        else -> "SYSTEM"
                    },
                ),
                // Optional flow pre-selection ("KYC_EVENT" / "KYB_EVENT" /
                // "CUSTOM_EVENT"); null lets the user pick in-SDK. The SDK checks
                // the eventType / workflowId combination.
                eventType = call.argument<String>("eventType"),
                // Optional UI language ("en" / "zh"); absent keeps English — the
                // native default, which does not follow the device locale.
                language = when (call.argument<String>("language")) {
                    "zh" -> UILanguage.ZH
                    else -> UILanguage.EN
                },
                shareToken = call.argument<String>("shareToken"),
                // The channel decodes these as HashMap / ArrayList / Int / Long /
                // Double / Boolean / String / null — the value types the SDK's
                // field codec takes; it validates keys, depth and size.
                customFields = call.argument<Map<String, Any?>>("customFields"),
                eventFields = call.argument<Map<String, Any?>>("eventFields"),
                workflowId = call.argument<String>("workflowId"),
            )
        } catch (e: IllegalArgumentException) {
            // Mirrors the iOS façade: invalid input is a failed terminal status,
            // not a channel error.
            SdkLogging.setLogger(null)
            result.success(
                mapOf(
                    "status" to "failed",
                    "errorType" to "initialization",
                    "errorCode" to INIT_INVALID_INPUT,
                    "errorMessage" to (e.message ?: "invalid input"),
                    "executionId" to null,
                ),
            )
            return
        }

        pendingResult = result
        activity.startActivityForResult(contract.createIntent(activity, input), REQUEST_CODE)
    }

    // ActivityResultListener

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val pending = pendingResult ?: return true
        pendingResult = null
        val completion = contract.parseResult(resultCode, data)
        SdkLogging.setLogger(null)
        pending.success(completion.toMap())
        return true
    }
}

private fun WIDTHStatus.wireName(): String = when (this) {
    WIDTHStatus.Pending -> "pending"
    WIDTHStatus.Approved -> "approved"
    WIDTHStatus.FinallyRejected -> "finallyRejected"
    WIDTHStatus.Incomplete -> "incomplete"
    WIDTHStatus.Failed -> "failed"
    WIDTHStatus.Cancelled -> "cancelled"
}

private fun WIDTHException.wireType(): String = when (this) {
    is WIDTHException.Init -> "initialization"
    is WIDTHException.Network -> "network"
    is WIDTHException.Api -> "api"
    is WIDTHException.Permission -> "permission"
    is WIDTHException.Workflow -> "workflow"
    is WIDTHException.Unknown -> "unknown"
}

private fun WIDTHCompletionResult.toMap(): Map<String, Any?> = when (this) {
    is WIDTHCompletionResult.SuccessTermination -> mapOf(
        "status" to status.wireName(),
        "executionId" to executionId,
    )

    is WIDTHCompletionResult.AbnormalTermination -> mapOf(
        "status" to "failed",
        "errorType" to exception.wireType(),
        "errorCode" to exception.code,
        "errorMessage" to exception.message,
        "executionId" to executionId,
    )
}
