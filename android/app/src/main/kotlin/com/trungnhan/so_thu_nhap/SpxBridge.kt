package com.trungnhan.so_thu_nhap

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

object SpxBridge {
    @Volatile var sink: EventChannel.EventSink? = null
    @Volatile var launchAction: String? = null

    fun emit(type: String) {
        Handler(Looper.getMainLooper()).post {
            sink?.success(mapOf("type" to type))
        }
    }

    fun openDoiChieu() {
        launchAction = "doichieu"
        emit("doichieu")
    }

    fun openPending() {
        launchAction = "pending"
        emit("pending")
    }
}
