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

    // ---------------- Đối chiếu SPX (báo khi cuộn tab Đã giao hàng) ----------------
    private val dcLock = Any()

    private fun readObj(key: String): JSONObject = try { JSONObject(safeGetString(key, "{}")) } catch (_: Exception) { JSONObject() }

    private fun strMap(key: String): Map<String, String> {
        val o = readObj(key)
        val m = HashMap<String, String>()
        for (k in o.keys()) m[k] = o.optString(k)
        return m
    }

    /** Ghi thẻ vừa thấy. Trả về true nếu có thẻ mới hoặc đổi dữ liệu. */
    fun recordDcCards(cards: List<DcCard>): Boolean {
        synchronized(dcLock) {
            return try {
                val o = readObj("dc_scans")
                var changed = false
                for (c in cards) {
                    val old = o.optJSONObject(c.code)
                    val d = if (c.cardDate.isEmpty() && old != null) old.optString("d") else c.cardDate
                    if (old != null && old.optString("d") == d && old.optString("a") == c.dep && old.optString("b") == c.arr) continue
                    val j = JSONObject()
                    j.put("d", d); j.put("a", c.dep); j.put("b", c.arr)
                    o.put(c.code, j)
                    changed = true
                }
                if (changed) p.edit().putString("dc_scans", o.toString()).apply()
                changed
            } catch (_: Exception) { false }
        }
    }

    fun dcScans(): Map<String, DcCard> {
        synchronized(dcLock) {
            val o = readObj("dc_scans")
            val m = HashMap<String, DcCard>()
            for (k in o.keys()) {
                val j = o.optJSONObject(k) ?: continue
                m[k] = DcCard(k, j.optString("d"), j.optString("a"), j.optString("b"))
            }
            return m
        }
    }

    fun dcSo(): Map<String, String> = synchronized(dcLock) { strMap("dc_so") }
    fun dcDone(): Map<String, String> = synchronized(dcLock) { strMap("dc_done") }

    /** Ngày đầu kỳ anh đang xem ở màn Đối chiếu (yyyy-MM-dd), để thông báo "Đủ rồi" khi cuộn tới. */
    var dcFrom: String?
        get() = try { safeGetString("dc_from", "").ifBlank { null } } catch (_: Exception) { null }
        set(v) { try { p.edit().putString("dc_from", v ?: "").apply() } catch (_: Exception) {} }

    /** Số chuyến sổ theo ngày (mọi chuyến): yyyy-MM-dd → số. */
    fun dcSoDays(): Map<String, Int> = synchronized(dcLock) {
        val o = readObj("dc_so_days")
        val m = HashMap<String, Int>()
        for (k in o.keys()) m[k] = o.optInt(k)
        m
    }

    fun setDcSoDays(m: Map<String, Int>) {
        synchronized(dcLock) {
            try { p.edit().putString("dc_so_days", JSONObject(m as Map<*, *>).toString()).apply() } catch (_: Exception) {}
        }
    }

    /** Flutter gửi sang: mã → ngày trong sổ, mã → ngày "Đã giao hàng" đã biết. */
    fun setDcSync(so: Map<String, String>, done: Map<String, String>) {
        synchronized(dcLock) {
            try {
                p.edit().putString("dc_so", JSONObject(so as Map<*, *>).toString()).putString("dc_done", JSONObject(done as Map<*, *>).toString()).apply()
            } catch (_: Exception) {}
        }
    }
}
