package com.trungnhan.so_thu_nhap

import android.accessibilityservice.AccessibilityService
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import androidx.core.app.NotificationCompat
import java.util.regex.Pattern

class SpxAccessibilityService : AccessibilityService() {
    private val handler = Handler(Looper.getMainLooper())
    private var pending: Runnable? = null
    private lateinit var store: SpxStore
    @Volatile private var lastCode: String? = null
    private var lastText: String = ""
    private var lastAt: Long = 0

    override fun onCreate() {
        super.onCreate()
        try { store = SpxStore(this) } catch (_: Exception) {}
        try { ensureChannel() } catch (_: Exception) {}
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        try {
            if (event == null) return
            val pkg = event.packageName?.toString() ?: return
            if (pkg == packageName) return
            if (pkg.startsWith("com.android.") || pkg.startsWith("android") || pkg.contains("systemui") || pkg.contains("launcher")) return
            val label = labelOf(pkg)
            if (!this::store.isInitialized) {
                try { store = SpxStore(this) } catch (_: Exception) { return }
            }
            val detected = store.detectedPackage
            val candidate = isCandidate(pkg, label)
            if (detected != null && pkg != detected && !candidate) return

            pending?.let { handler.removeCallbacks(it) }
            val evPkg = pkg
            val evLabel = label
            pending = Runnable { process(evPkg, evLabel) }
            handler.postDelayed(pending!!, 800)
        } catch (_: Exception) {}
    }

    override fun onInterrupt() {}

    private fun process(pkg: String, label: String) {
        try {
            if (!this::store.isInitialized) {
                try { store = SpxStore(this) } catch (_: Exception) { return }
            }
            val root = rootInActiveWindow ?: return
            val text = try { flatten(root) } finally { try { root.recycle() } catch (_: Exception) {} }
            if (text.isBlank()) return
            val now = System.currentTimeMillis()
            if (text == lastText && now - lastAt < 4000) return

            val hasCode = CODE.matcher(text).find()
            val isDetail = text.contains("Thông tin nhiệm vụ")
            // Tab Cần giao cũng phải vào chuyến chờ — không lọc theo trạng thái giao.
            val isList = isLineHaulList(text, hasCode)

            // Nhận diện một lần: màn danh sách Line Haul (mọi tab), không phụ thuộc phiên bản.
            if (store.detectedPackage == null && isList) {
                store.detectedPackage = pkg
                store.detectedLabel = if (label.isBlank()) "Tài xế" else label
                try { SpxBridge.emit("status") } catch (_: Exception) {}
            }
            val detected = store.detectedPackage
            if (detected != null && pkg != detected) return
            if (detected == null && !isList) return

            if (hasCode) lastCode = lastCodeIn(text) ?: lastCode
            if (!isList && !isDetail) return
            lastText = text
            lastAt = now
            store.enqueue(text, lastCode, pkg, label)
            if (isList) {
                val fresh = store.unknownOf(codesIn(text))
                if (fresh.isNotEmpty()) {
                    store.addKnown(fresh)
                    try { notifyNew(fresh.size) } catch (_: Exception) {}
                }
            }
            try { SpxBridge.emit("captures") } catch (_: Exception) {}
        } catch (_: Exception) {}
    }

    // Thu thập cả nút nằm ngoài màn (danh sách ngang). Không lọc isVisibleToUser.
    private fun flatten(node: AccessibilityNodeInfo?): String {
        if (node == null) return ""
        val sb = StringBuilder()
        fun walk(n: AccessibilityNodeInfo) {
            val t = n.text?.toString()?.trim().orEmpty()
            if (t.isNotEmpty()) sb.append(t).append('\n')
            else {
                val d = n.contentDescription?.toString()?.trim().orEmpty()
                if (d.isNotEmpty()) sb.append(d).append('\n')
            }
            for (i in 0 until n.childCount) {
                val c = n.getChild(i) ?: continue
                try { walk(c) } finally { try { c.recycle() } catch (_: Exception) {} }
            }
        }
        walk(node)
        return sb.toString()
    }

    private fun labelOf(pkg: String): String {
        return try {
            val ai = packageManager.getApplicationInfo(pkg, 0)
            packageManager.getApplicationLabel(ai).toString()
        } catch (_: Exception) { "" }
    }

    private fun isCandidate(pkg: String, label: String): Boolean {
        if (pkg == packageName) return false
        val l = label.lowercase()
        if (l.contains("tài xế") || l.contains("tai xe") || l.contains("tài xe")) return true
        if (pkg.startsWith("com.shopee.")) {
            // Loại app khách (…express, không phải driver).
            if (pkg.contains(".express") && !pkg.contains("driver")) return false
            if (pkg.contains("driver") || pkg.contains("spx") || pkg.contains("fms")) return true
        }
        return false
    }

    // Đồng bộ với Dart isLineHaulList trong lib/spx_parser.dart.
    private fun isLineHaulList(text: String, hasCode: Boolean): Boolean {
        if (!hasCode) return false
        if (text.contains("Line Haul") || text.contains("Chuyến xe")) return true
        if (text.contains("Cần giao")) return true
        if (DELIVERED_TAB.matcher(text).find()) return true
        if (STATIONS.matcher(text).find() && !text.contains("Thông tin nhiệm vụ")) return true
        return false
    }

    private fun lastCodeIn(text: String): String? {
        val m = CODE.matcher(text)
        var last: String? = null
        while (m.find()) last = m.group()
        return last?.uppercase()
    }

    private fun codesIn(text: String): List<String> {
        val m = CODE.matcher(text)
        val s = LinkedHashSet<String>()
        while (m.find()) s.add(m.group()!!.uppercase())
        return s.toList()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        val mgr = getSystemService(NotificationManager::class.java) ?: return
        val ch = NotificationChannel(CH, "Chuyến từ SPX", NotificationManager.IMPORTANCE_DEFAULT)
        ch.description = "Báo khi Sổ Thu Nhập lấy được chuyến từ app SPX Tài xế"
        mgr.createNotificationChannel(ch)
    }

    private fun notifyNew(count: Int) {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_OPEN_PENDING, true)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        val pi = PendingIntent.getActivity(this, 1, intent, flags)
        val text = if (count == 1) "Đã lấy 1 chuyến từ SPX. Bấm để chọn giá và lưu."
        else "Đã lấy $count chuyến từ SPX. Bấm để chọn giá và lưu."
        val n = NotificationCompat.Builder(this, CH)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Sổ Thu Nhập")
            .setContentText(text)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .build()
        val mgr = getSystemService(NotificationManager::class.java) ?: return
        try { mgr.notify(42, n) } catch (_: Exception) {}
    }

    companion object {
        const val CH = "spx_capture"
        const val EXTRA_OPEN_PENDING = "open_pending"
        val CODE: Pattern = Pattern.compile("LT[0-9][0-9A-Z]{10,}", Pattern.CASE_INSENSITIVE)
        val STATIONS: Pattern = Pattern.compile("\\d+\\s*Trạm")
        val DELIVERED_TAB: Pattern = Pattern.compile("Đã giao hàng\\s*\\(\\d+\\)")
    }
}
