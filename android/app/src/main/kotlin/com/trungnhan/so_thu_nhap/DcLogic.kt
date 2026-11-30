package com.trungnhan.so_thu_nhap

/**
 * Đối chiếu SPX phía native (không phụ thuộc Android) để báo khi đang cuộn tab Đã giao hàng.
 * Đồng bộ quy tắc ngày với lib/doi_chieu.dart (SpxScan.effectiveDate) và lib/spx_parser.dart.
 */
data class DcCard(val code: String, val cardDate: String, val dep: String, val arr: String)

object DcLogic {
    private val CODE = Regex("LT[0-9][0-9A-Z]{10,}", RegexOption.IGNORE_CASE)
    private val YMD = Regex("\\b(\\d{4})[/-](\\d{1,2})[/-](\\d{1,2})\\b")
    private val DMY = Regex("\\b(\\d{1,2})[/-](\\d{1,2})[/-](\\d{2,4})\\b")
    private val TIME = Regex("\\b([01]?\\d|2[0-3]):([0-5]\\d)\\b")
    private val STATIONS = Regex("\\d+\\s*Trạm")

    private fun ymd(y: Int, m: Int, d: Int): String? =
        if (m in 1..12 && d in 1..31) "%04d-%02d-%02d".format(y, m, d) else null

    /** Ngày cuối cùng trong đoạn (theo vị trí), chuẩn yyyy-MM-dd. */
    fun lastDate(s: String): String? {
        var best: String? = null
        var at = -1
        for (m in YMD.findAll(s)) {
            val v = ymd(m.groupValues[1].toInt(), m.groupValues[2].toInt(), m.groupValues[3].toInt())
            if (v != null && m.range.first >= at) { best = v; at = m.range.first }
        }
        for (m in DMY.findAll(s)) {
            var y = m.groupValues[3].toInt()
            if (y < 100) y += 2000
            val v = ymd(y, m.groupValues[2].toInt(), m.groupValues[1].toInt())
            if (v != null && m.range.first >= at) { best = v; at = m.range.first }
        }
        return best
    }

    private fun norm(h: String, m: String) = "${h.padStart(2, '0')}:$m"

    /** Tách thẻ trên màn danh sách: mã, ngày thẻ, giờ đi, giờ đến. */
    fun parseCards(text: String, today: String): List<DcCard> {
        val ms = CODE.findAll(text).toList()
        val out = ArrayList<DcCard>()
        val seen = HashSet<String>()
        for (i in ms.indices) {
            val code = ms[i].value.uppercase()
            if (!seen.add(code)) continue
            val beforeStart = if (i == 0) 0 else ms[i - 1].range.last + 1
            val before = text.substring(beforeStart, ms[i].range.first)
            val afterEnd = if (i + 1 < ms.size) ms[i + 1].range.first else text.length
            var after = text.substring(ms[i].range.last + 1, afterEnd)
            val st = STATIONS.find(after)
            if (st != null) after = after.substring(0, st.range.first)
            val date = lastDate(before) ?: lastDate(after) ?: today
            val times = TIME.findAll(after).map { norm(it.groupValues[1], it.groupValues[2]) }.toList()
            if (times.isEmpty()) continue
            out.add(DcCard(code, date, times.first(), if (times.size >= 2) times.last() else ""))
        }
        return out
    }

    private fun minutes(t: String): Int? {
        val p = t.split(":")
        if (p.size != 2) return null
        val h = p[0].toIntOrNull() ?: return null
        val m = p[1].toIntOrNull() ?: return null
        return h * 60 + m
    }

    private fun plusOneDay(d: String): String {
        return try {
            val c = java.util.Calendar.getInstance()
            val p = d.split("-").map { it.toInt() }
            c.clear()
            c.set(p[0], p[1] - 1, p[2])
            c.add(java.util.Calendar.DAY_OF_MONTH, 1)
            "%04d-%02d-%02d".format(c.get(java.util.Calendar.YEAR), c.get(java.util.Calendar.MONTH) + 1, c.get(java.util.Calendar.DAY_OF_MONTH))
        } catch (_: Exception) { d }
    }

    /** Ngày tính: ngày "Đã giao hàng" nếu đã biết; không thì ngày thẻ, qua đêm (giờ đến < giờ đi) cộng 1 ngày. */
    fun effective(c: DcCard, done: String?): String {
        if (!done.isNullOrBlank()) return done
        val a = minutes(c.dep)
        val b = minutes(c.arr)
        return if (a != null && b != null && b < a) plusOneDay(c.cardDate) else c.cardDate
    }

    /** Màn giống tab Đã giao hàng: có thẻ ngày trước hôm nay (tab Cần giao chỉ có chuyến hôm nay/sắp tới). */
    fun looksDelivered(cards: List<DcCard>, today: String): Boolean = cards.any { it.cardDate < today }

    data class Summary(val month: String, val scanned: Int, val need: Int)

    /** Tóm tắt tháng [month]: số thẻ đã quét có ngày tính trong tháng, số cần xem (thiếu trong sổ hoặc khác ngày sổ). */
    fun summary(month: String, scans: Map<String, DcCard>, so: Map<String, String>, done: Map<String, String>): Summary {
        var n = 0
        var need = 0
        for ((code, c) in scans) {
            val eff = effective(c, done[code])
            if (!eff.startsWith(month)) continue
            n++
            val s = so[code]
            if (s == null || s != eff) need++
        }
        return Summary(month, n, need)
    }

    /** Tháng của lượt quét hiện tại: tháng của ngày tính mới nhất trong các thẻ vừa thấy. */
    fun monthOf(cards: List<DcCard>, done: Map<String, String>): String? =
        cards.map { effective(it, done[it.code]) }.maxOrNull()?.take(7)

    fun message(s: Summary): String {
        val m = s.month.substringAfter('-').trimStart('0')
        val tail = if (s.need > 0) "${s.need} cần xem" else "tất cả khớp sổ"
        return "Đối chiếu SPX: đã quét ${s.scanned} chuyến tháng $m, $tail"
    }
}
