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
            // Thẻ bị cắt mép không có ngày: để trống (không đoán là hôm nay), giữ ngày đã lưu trước đó.
            val date = lastDate(before) ?: lastDate(after) ?: ""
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

    private fun minusDays(d: String, n: Int): String {
        return try {
            val c = java.util.Calendar.getInstance()
            val p = d.split("-").map { it.toInt() }
            c.clear()
            c.set(p[0], p[1] - 1, p[2])
            c.add(java.util.Calendar.DAY_OF_MONTH, -n)
            "%04d-%02d-%02d".format(c.get(java.util.Calendar.YEAR), c.get(java.util.Calendar.MONTH) + 1, c.get(java.util.Calendar.DAY_OF_MONTH))
        } catch (_: Exception) { d }
    }

    /**
     * Mã được tự đưa vào Chuyến chờ (và báo "Đã lấy N chuyến"): bỏ thẻ cũ hơn hôm nay − 2 ngày (tab Đã giao hàng).
     * Đồng bộ với autoPendingCutoff trong lib/spx_capture.dart.
     */
    fun autoPendingCodes(codes: List<String>, cards: List<DcCard>, today: String): List<String> {
        val cutoff = minusDays(today, 2)
        val screenOld = cards.any { it.cardDate.isNotEmpty() && it.cardDate < cutoff }
        // Thẻ cũ, và thẻ cắt mép (không thấy ngày) nằm chung màn với thẻ cũ.
        val old = cards.filter { (it.cardDate.isNotEmpty() && it.cardDate < cutoff) || (it.cardDate.isEmpty() && screenOld) }.map { it.code.uppercase() }.toHashSet()
        return codes.filter { it.uppercase() !in old }
    }

    /** Ngày tính: ngày "Đã giao hàng" nếu đã biết; không thì ngày thẻ, qua đêm (giờ đến < giờ đi) cộng 1 ngày. */
    fun effective(c: DcCard, done: String?): String {
        if (!done.isNullOrBlank()) return done
        if (c.cardDate.isEmpty()) return ""
        val a = minutes(c.dep)
        val b = minutes(c.arr)
        return if (a != null && b != null && b < a) plusOneDay(c.cardDate) else c.cardDate
    }

    /** Màn giống tab Đã giao hàng: có thẻ ngày trước hôm nay (tab Cần giao chỉ có chuyến hôm nay/sắp tới). */
    fun looksDelivered(cards: List<DcCard>, today: String): Boolean = cards.any { it.cardDate.isNotEmpty() && it.cardDate < today }

    data class Summary(val month: String, val scanned: Int, val need: Int, val lechNgay: Int = 0)

    /** Tóm tắt tháng [month], so MÃ TRIP trước (trên cả sổ): [need] = mã chưa có trong sổ; [lechNgay] = khớp mã nhưng khác ngày. */
    fun summary(month: String, scans: Map<String, DcCard>, so: Map<String, String>, done: Map<String, String>): Summary {
        var n = 0
        var need = 0
        var lech = 0
        for ((code, c) in scans) {
            val eff = effective(c, done[code])
            val s = so[code.uppercase()]
            if (!eff.startsWith(month) && !(s != null && s.startsWith(month))) continue
            n++
            if (s == null) need++ else if (eff.isNotEmpty() && s != eff) lech++
        }
        return Summary(month, n, need, lech)
    }

    /** Tháng của lượt quét hiện tại: tháng của ngày tính mới nhất trong các thẻ vừa thấy. */
    fun monthOf(cards: List<DcCard>, done: Map<String, String>): String? =
        cards.map { effective(it, done[it.code]) }.filter { it.isNotEmpty() }.maxOrNull()?.take(7)

    fun message(s: Summary): String {
        val m = s.month.substringAfter('-').trimStart('0')
        var tail = if (s.need > 0) "${s.need} mã chưa có trong sổ" else "mã trip khớp sổ hết"
        if (s.lechNgay > 0) tail += ", ${s.lechNgay} lệch ngày"
        return "Đối chiếu SPX: đã quét ${s.scanned} chuyến tháng $m, $tail"
    }

    // ---------------- Tiến độ quét tab Đã giao hàng (một thông báo, cập nhật mỗi màn) ----------------

    /** dd/MM từ yyyy-MM-dd. */
    fun dm(ymd: String): String {
        val p = ymd.split("-")
        return if (p.size == 3) "${p[2]}/${p[1]}" else ymd
    }

    /**
     * Mốc đầu kỳ: [chosen] (ngày đầu tháng anh đang xem ở màn Đối chiếu) nếu không sau chuyến mới nhất
     * và không cũ hơn đầu tháng trước; không thì ngày 1 của tháng chuyến mới nhất.
     */
    fun rangeStart(newest: String?, chosen: String?): String? {
        if (newest.isNullOrEmpty()) return chosen?.ifEmpty { null }
        val own = newest.take(7) + "-01"
        if (!chosen.isNullOrEmpty() && chosen <= newest && chosen >= prevMonthStart(newest)) return chosen
        return own
    }

    private fun prevMonthStart(d: String): String {
        return try {
            val p = d.split("-").map { it.toInt() }
            var y = p[0]; var m = p[1] - 1
            if (m == 0) { m = 12; y -= 1 }
            "%04d-%02d-01".format(y, m)
        } catch (_: Exception) { d.take(7) + "-01" }
    }

    data class Progress(val total: Int, val inRange: Int, val fresh: Int, val oldest: String?, val newest: String?, val start: String?, val done: Boolean)

    /** [session]: mã → ngày tính của các thẻ đọc được trong lượt quét này. [fresh]: số mã mới ở màn vừa đọc. */
    fun progress(session: Map<String, String>, fresh: Int, chosenStart: String?): Progress {
        val dates = session.values.filter { it.isNotEmpty() }.sorted()
        val oldest = dates.firstOrNull()
        val newest = dates.lastOrNull()
        val start = rangeStart(newest, chosenStart)
        // Đủ khi đã thấy thẻ trước mốc; hoặc đang ở đúng ngày mốc mà kéo tiếp không còn thẻ mới (hết ngày đầu kỳ / hết danh sách).
        val done = start != null && oldest != null && (oldest < start || (oldest == start && fresh == 0))
        val inRange = if (start == null) session.size else session.values.count { it.isEmpty() || it >= start }
        return Progress(session.size, inRange, fresh, oldest, newest, start, done)
    }

    /** Số chuyến sổ đã lưu trong khoảng [from]..[to] (theo ngày). */
    fun soCount(soDays: Map<String, Int>, from: String?, to: String?): Int? {
        if (from == null || to == null || soDays.isEmpty()) return null
        return soDays.entries.filter { it.key >= from && it.key <= to }.sumOf { it.value }
    }

    /** [so]: số chuyến STN đã lưu trong kỳ (null nếu chưa đồng bộ từ app). */
    fun progressMessage(p: Progress, so: Int? = null): String = when {
        p.done && so != null -> "Đủ rồi: app Tài xế ${p.inRange} chuyến, STN đã lưu $so chuyến. Mở Đối chiếu"
        p.done -> "Đủ rồi, ${p.inRange} chuyến, mở Đối chiếu"
        p.fresh > 0 -> if (p.oldest != null) "Đã đọc ${p.total} chuyến (đến ${dm(p.oldest)}), kéo tiếp xuống" else "Đã đọc ${p.total} chuyến, kéo tiếp xuống"
        else -> "Trang này đã đọc rồi, kéo tiếp"
    }
}
