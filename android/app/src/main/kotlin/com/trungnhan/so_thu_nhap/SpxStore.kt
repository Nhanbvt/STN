package com.trungnhan.so_thu_nhap

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/** Hàng chờ chữ màn SPX và tên gói đã nhận diện (SharedPreferences). */
class SpxStore(ctx: Context) {
    private val p = ctx.applicationContext.getSharedPreferences("spx_capture", Context.MODE_PRIVATE)

    var detectedPackage: String?
        get() = try { p.getString("pkg", null)?.ifBlank { null } } catch (_: Exception) { null }
        set(v) { try { p.edit().putString("pkg", v).apply() } catch (_: Exception) {} }

    var detectedLabel: String?
        get() = try { p.getString("label", null)?.ifBlank { null } } catch (_: Exception) { null }
        set(v) { try { p.edit().putString("label", v).apply() } catch (_: Exception) {} }

    fun resetPackage() {
        try { p.edit().remove("pkg").remove("label").apply() } catch (_: Exception) {}
    }

    fun enqueue(text: String, lastCode: String?, pkg: String?, label: String?) {
        try {
            val arr = parseArray(safeGetString("queue", "[]"))
            // Bỏ khung trùng hệt khung đã chờ (cuộn qua lại tab Đã giao hàng).
            for (i in 0 until arr.length()) {
                if (arr.optJSONObject(i)?.optString("text") == text) return
            }
            val o = JSONObject()
            o.put("text", text)
            o.put("lastCode", lastCode ?: "")
            o.put("package", pkg ?: "")
            o.put("label", label ?: "")
            arr.put(o)
            // Giữ tối đa 80 khung hình (đủ cho một lượt cuộn hết tab Đã giao hàng trong tháng).
            while (arr.length() > 80) arr.remove(0)
            p.edit().putString("queue", arr.toString()).apply()
        } catch (_: Exception) {}
    }

    // Service và Flutter mỗi bên một SpxStore nhưng chung file prefs.
    // Khóa tiến trình để hai bên không ghi đè nhau. Dùng apply() (cập nhật bộ nhớ ngay,
    // ghi đĩa nền) — không dùng commit() trên luồng chính của Trợ năng, dễ bị hệ thống tắt service.
    fun knownCodes(): MutableSet<String> {
        synchronized(knownLock) { return readKnownLocked() }
    }

    fun addKnown(codes: Collection<String>) {
        synchronized(knownLock) {
            try {
                val s = readKnownLocked()
                var changed = false
                for (c in codes) {
                    val u = c.trim().uppercase()
                    if (u.isNotEmpty() && s.add(u)) changed = true
                }
                if (changed) writeKnownLocked(s)
            } catch (_: Exception) {}
        }
    }

    fun removeKnown(codes: Collection<String>) {
        synchronized(knownLock) {
            try {
                val s = readKnownLocked()
                var changed = false
                for (c in codes) {
                    val u = c.trim().uppercase()
                    if (u.isNotEmpty() && s.remove(u)) changed = true
                }
                if (changed) writeKnownLocked(s)
            } catch (_: Exception) {}
        }
    }

    fun unknownOf(codes: Collection<String>): List<String> {
        synchronized(knownLock) {
            return try {
                val known = readKnownLocked()
                val out = ArrayList<String>()
                val seen = HashSet<String>()
                for (c in codes) {
                    val u = c.trim().uppercase()
                    if (u.isEmpty() || !seen.add(u) || u in known) continue
                    out.add(u)
                }
                out
            } catch (_: Exception) {
                ArrayList()
            }
        }
    }

    private fun readKnownLocked(): MutableSet<String> {
        return try {
            val arr = parseArray(safeGetString("known_codes", "[]"))
            val s = HashSet<String>()
            for (i in 0 until arr.length()) s.add(arr.optString(i).uppercase())
            s
        } catch (_: Exception) {
            try { p.edit().remove("known_codes").apply() } catch (_: Exception) {}
            HashSet()
        }
    }

    private fun writeKnownLocked(s: Set<String>) {
        val arr = JSONArray()
        for (c in s) arr.put(c)
        p.edit().putString("known_codes", arr.toString()).apply()
    }

    fun takeQueue(): List<Map<String, String>> {
        return try {
            val arr = parseArray(safeGetString("queue", "[]"))
            p.edit().putString("queue", "[]").apply()
            val out = ArrayList<Map<String, String>>(arr.length())
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                out.add(mapOf(
                    "text" to o.optString("text"),
                    "lastCode" to o.optString("lastCode"),
                    "package" to o.optString("package"),
                    "label" to o.optString("label"),
                ))
            }
            out
        } catch (_: Exception) {
            try { p.edit().putString("queue", "[]").apply() } catch (_: Exception) {}
            emptyList()
        }
    }

    /** getString có thể ném ClassCastException nếu lần trước lưu kiểu khác (Set). */
    private fun safeGetString(key: String, default: String): String {
        return try {
            p.getString(key, default) ?: default
        } catch (_: ClassCastException) {
            try { p.edit().remove(key).apply() } catch (_: Exception) {}
            default
        }
    }

    private fun parseArray(raw: String): JSONArray {
        return try { JSONArray(raw) } catch (_: Exception) { JSONArray() }
    }

    companion object {
        private val knownLock = Any()
    }
}
