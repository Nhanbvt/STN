package com.trungnhan.so_thu_nhap

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.view.accessibility.AccessibilityManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

object SpxPlugin {
    fun register(engine: FlutterEngine, activity: Activity) {
        val store = SpxStore(activity)
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.trungnhan.so_thu_nhap/spx")
            .setMethodCallHandler { call, result ->
                try {
                when (call.method) {
                    "isEnabled" -> result.success(isEnabled(activity))
                    "openAccessibilitySettings" -> {
                        activity.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        result.success(null)
                    }
                    "openAppInfo" -> {
                        val i = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null))
                        activity.startActivity(i)
                        result.success(null)
                    }
                    "detectedPackage" -> result.success(store.detectedPackage)
                    "detectedLabel" -> result.success(store.detectedLabel)
                    "resetDetectedPackage" -> { store.resetPackage(); result.success(null) }
                    "takeQueue" -> result.success(store.takeQueue())
                    "syncKnownCodes" -> {
                        val raw = call.arguments
                        val codes = ArrayList<String>()
                        if (raw is List<*>) {
                            for (e in raw) if (e != null) codes.add(e.toString())
                        }
                        store.addKnown(codes)
                        result.success(null)
                    }
                    "forgetKnownCodes" -> {
                        val raw = call.arguments
                        val codes = ArrayList<String>()
                        if (raw is List<*>) {
                            for (e in raw) if (e != null) codes.add(e.toString())
                        }
                        store.removeKnown(codes)
                        result.success(null)
                    }
                    "syncDoiChieu" -> {
                        val args = call.arguments as? Map<*, *>
                        fun toMap(x: Any?): Map<String, String> {
                            val m = HashMap<String, String>()
                            if (x is Map<*, *>) for ((k, v) in x) if (k != null && v != null) m[k.toString().uppercase()] = v.toString()
                            return m
                        }
                        store.setDcSync(toMap(args?.get("so")), toMap(args?.get("done")))
                        val from = args?.get("from")?.toString()
                        if (!from.isNullOrBlank()) store.dcFrom = from
                        val days = args?.get("soDays")
                        if (days is Map<*, *>) {
                            val m = HashMap<String, Int>()
                            for ((k, v) in days) if (k != null && v is Number) m[k.toString()] = v.toInt()
                            store.setDcSoDays(m)
                        }
                        result.success(null)
                    }
                    "consumeLaunchAction" -> {
                        val a = if (activity.intent?.getBooleanExtra(SpxAccessibilityService.EXTRA_OPEN_PENDING, false) == true) {
                            activity.intent.putExtra(SpxAccessibilityService.EXTRA_OPEN_PENDING, false)
                            "pending"
                        } else if (activity.intent?.getBooleanExtra(SpxAccessibilityService.EXTRA_OPEN_DOICHIEU, false) == true) {
                            activity.intent.putExtra(SpxAccessibilityService.EXTRA_OPEN_DOICHIEU, false)
                            "doichieu"
                        } else SpxBridge.launchAction
                        SpxBridge.launchAction = null
                        result.success(a)
                    }
                    else -> result.notImplemented()
                }
                } catch (_: Exception) {
                    try { result.success(null) } catch (_: Exception) {}
                }
            }
        EventChannel(engine.dartExecutor.binaryMessenger, "com.trungnhan.so_thu_nhap/spx_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink?) { SpxBridge.sink = sink }
                override fun onCancel(args: Any?) { SpxBridge.sink = null }
            })
    }

    fun handleIntent(intent: Intent?) {
        if (intent?.getBooleanExtra(SpxAccessibilityService.EXTRA_OPEN_PENDING, false) == true) {
            SpxBridge.openPending()
        } else if (intent?.getBooleanExtra(SpxAccessibilityService.EXTRA_OPEN_DOICHIEU, false) == true) {
            SpxBridge.openDoiChieu()
        }
    }

    private fun isEnabled(ctx: Context): Boolean {
        return try {
            val am = ctx.getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager ?: return false
            val list = am.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK) ?: return false
            val me = "${ctx.packageName}/${ctx.packageName}.SpxAccessibilityService"
            list.any { it.resolveName(ctx) == me || it.id.contains("SpxAccessibilityService") }
        } catch (_: Exception) { false }
    }

    private fun AccessibilityServiceInfo.resolveName(ctx: Context): String {
        return try { resolveToServiceInfo(ctx) } catch (_: Exception) { id }
    }

    private fun AccessibilityServiceInfo.resolveToServiceInfo(ctx: Context): String = id
}
