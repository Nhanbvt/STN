package com.trungnhan.so_thu_nhap

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/** Hàng chờ chữ màn SPX và tên gói đã nhận diện (SharedPreferences). */
class SpxStore(ctx: Context) {
    private val p = ctx.applicationContext.getSharedPreferences("spx_capture", Context.MODE_PRIVATE)

    var detectedPackage: String?
        get() = p.getString("pkg", null)?.ifBlank { null }
        set(v) { p.edit().putString("pkg", v).apply() }

    var detectedLabel: String?
        get() = p.getString("label", null)?.ifBlank { null }
        set(v) { p.edit().putString("label", v).apply() }

    fun resetPackage() {
        p.edit().remove("pkg").remove("label").apply()
    }

    fun enqueue(text: String, lastCode: String?, pkg: String?, label: String?) {
        val arr = JSONArray(p.getString("queue", "[]"))
        val o = JSONObject()
        o.put("text", text)
        o.put("lastCode", lastCode ?: "")
        o.put("package", pkg ?: "")
        o.put("label", label ?: "")
        arr.put(o)
        // Giữ tối đa 20 khung hình.
        while (arr.length() > 20) arr.remove(0)
        p.edit().putString("queue", arr.toString()).apply()
    }

    fun knownCodes(): MutableSet<String> {
        val arr = JSONArray(p.getString("known_codes", "[]"))
        val s = HashSet<String>()
        for (i in 0 until arr.length()) s.add(arr.optString(i).uppercase())
        return s
    }

    fun addKnown(codes: Collection<String>) {
        val s = knownCodes()
        var changed = false
        for (c in codes) {
            val u = c.trim().uppercase()
            if (u.isNotEmpty() && s.add(u)) changed = true
        }
        if (changed) {
            val arr = JSONArray()
            for (c in s) arr.put(c)
            p.edit().putString("known_codes", arr.toString()).apply()
        }
    }

    fun removeKnown(codes: Collection<String>) {
        val s = knownCodes()
        var changed = false
        for (c in codes) {
            val u = c.trim().uppercase()
            if (u.isNotEmpty() && s.remove(u)) changed = true
        }
        if (changed) {
            val arr = JSONArray()
            for (c in s) arr.put(c)
            // commit() để service đọc được tập mới ngay, không đợi apply() bất đồng bộ.
            p.edit().putString("known_codes", arr.toString()).commit()
        }
    }

    fun unknownOf(codes: Collection<String>): List<String> {
        val known = knownCodes()
        val out = ArrayList<String>()
        val seen = HashSet<String>()
        for (c in codes) {
            val u = c.trim().uppercase()
            if (u.isEmpty() || !seen.add(u) || u in known) continue
            out.add(u)
        }
        return out
    }

    fun takeQueue(): List<Map<String, String>> {
        val arr = JSONArray(p.getString("queue", "[]"))
        p.edit().putString("queue", "[]").apply()
        val out = ArrayList<Map<String, String>>(arr.length())
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            out.add(mapOf(
                "text" to o.optString("text"),
                "lastCode" to o.optString("lastCode"),
                "package" to o.optString("package"),
                "label" to o.optString("label"),
            ))
        }
        return out
    }
}
