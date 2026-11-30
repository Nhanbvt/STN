package com.trungnhan.so_thu_nhap

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DcLogicTest {
    private val tab = """
Cần giao (0)
Đã giao hàng (88)
29/11/2026
LT0DCTEST00012
22:00
01:20
BD B Mega SOC
HCM D12 Hub
2 Trạm
2026-11-29
LT0DCTEST00023
16:00 BD B Mega SOC → 18:20 HCM D12 Hub
2 Trạm
28/11/2026
LT0DCTEST00034
10:00
12:10
GV Hub
BD A Mega SOC
2 Trạm
"""

    @Test fun parseAndEffectiveDate() {
        val cards = DcLogic.parseCards(tab, "2026-11-30")
        assertEquals(listOf("LT0DCTEST00012", "LT0DCTEST00023", "LT0DCTEST00034"), cards.map { it.code })
        assertEquals(DcCard("LT0DCTEST00012", "2026-11-29", "22:00", "01:20"), cards[0])
        assertEquals("2026-11-30", DcLogic.effective(cards[0], null)) // qua đêm
        assertEquals("2026-11-29", DcLogic.effective(cards[1], null))
        assertEquals("2026-11-30", DcLogic.effective(cards[1], "2026-11-30")) // ngày Đã giao hàng thắng
        assertTrue(DcLogic.looksDelivered(cards, "2026-11-30"))
        assertFalse(DcLogic.looksDelivered(listOf(DcCard("LT0X", "2026-11-30", "14:00", "18:20")), "2026-11-30"))
    }

    @Test fun summaryAndMessage() {
        val cards = DcLogic.parseCards(tab, "2026-11-30")
        val scans = cards.associateBy { it.code }
        val so = mapOf("LT0DCTEST00012" to "2026-11-30", "LT0DCTEST00023" to "2026-11-29")
        val done = mapOf("LT0DCTEST00023" to "2026-11-30")
        assertEquals("2026-11", DcLogic.monthOf(cards, done))
        val s = DcLogic.summary("2026-11", scans, so, done)
        assertEquals(3, s.scanned)
        assertEquals(1, s.need) // so mã trước: chỉ 00034 thiếu trong sổ
        assertEquals(1, s.lechNgay) // 00023 khớp mã, lệch ngày
        assertEquals("Đối chiếu SPX: đã quét 3 chuyến tháng 11, 1 mã chưa có trong sổ, 1 lệch ngày", DcLogic.message(s))
        val ok = DcLogic.summary("2026-11", scans, so + mapOf("LT0DCTEST00023" to "2026-11-30", "LT0DCTEST00034" to "2026-11-28"), done)
        assertEquals("Đối chiếu SPX: đã quét 3 chuyến tháng 11, mã trip khớp sổ hết", DcLogic.message(ok))
        // Sổ ghi nhầm sang tháng 12 vẫn khớp mã (không tính là thiếu).
        val other = DcLogic.summary("2026-11", scans, so + mapOf("LT0DCTEST00034" to "2026-12-01"), done)
        assertEquals(0, other.need)
    }

    @Test fun oldDeliveredCardsDoNotAutoPend() {
        val cards = DcLogic.parseCards(tab, "2026-11-30")
        val codes = cards.map { it.code } + "LT0DCTESTNOCARD"
        // Hôm nay 30/11: mốc 28/11, cả ba thẻ còn nhận. Hôm 03/12: mốc 01/12, cả ba là thẻ cũ; mã không có thẻ vẫn nhận.
        assertEquals(codes, DcLogic.autoPendingCodes(codes, cards, "2026-11-30"))
        assertEquals(listOf("LT0DCTESTNOCARD"), DcLogic.autoPendingCodes(codes, cards, "2026-12-03"))
    }

    @Test fun cutCardHasNoGuessedDate() {
        val cut = "Đã giao hàng (88)\nLT0DCTEST00099\n09:00\nGV Hub\n11:00\nBD A Mega SOC\n2 Trạm\n"
        val c = DcLogic.parseCards(cut, "2026-11-30").single()
        assertEquals("", c.cardDate)
        assertEquals("", DcLogic.effective(c, null))
        assertFalse(DcLogic.looksDelivered(listOf(c), "2026-11-30"))
        // Thẻ cắt mép chung màn với thẻ cũ: không báo "Đã lấy"; đứng một mình (tab Cần giao) thì vẫn báo.
        val mixed = cut + "2026-11-20\nLT0DCTEST00222\n10:00\nBD B\n12:00\nD12\n2 Trạm\n"
        val cards = DcLogic.parseCards(mixed, "2026-11-30")
        assertEquals(emptyList<String>(), DcLogic.autoPendingCodes(listOf("LT0DCTEST00099", "LT0DCTEST00222"), cards, "2026-11-30"))
        assertEquals(listOf("LT0DCTEST00099"), DcLogic.autoPendingCodes(listOf("LT0DCTEST00099"), listOf(c), "2026-11-30"))
    }

    @Test fun scanProgressMessages() {
        val s1 = linkedMapOf("LT0A" to "2026-11-29", "LT0B" to "2026-11-18")
        val p1 = DcLogic.progress(s1, 2, null)
        assertEquals("Đã đọc 2 chuyến (đến 18/11), kéo tiếp xuống", DcLogic.progressMessage(p1))
        assertFalse(p1.done)
        assertEquals("Trang này đã đọc rồi, kéo tiếp", DcLogic.progressMessage(DcLogic.progress(s1, 0, null)))
        // Thấy thẻ tháng trước: đủ, chỉ đếm chuyến trong kỳ.
        val s2 = s1 + mapOf("LT0C" to "2026-11-01", "LT0D" to "2026-10-31")
        val p2 = DcLogic.progress(s2, 2, null)
        assertTrue(p2.done)
        assertEquals("Đủ rồi, 3 chuyến, mở Đối chiếu", DcLogic.progressMessage(p2))
        val so = DcLogic.soCount(mapOf("2026-10-31" to 2, "2026-11-01" to 1, "2026-11-18" to 1, "2026-11-29" to 2, "2026-11-30" to 1), p2.start, p2.newest)
        assertEquals(4, so)
        assertEquals("Đủ rồi: app Tài xế 3 chuyến, STN đã lưu 4 chuyến. Mở Đối chiếu", DcLogic.progressMessage(p2, so))
        assertEquals(null, DcLogic.soCount(emptyMap(), p2.start, p2.newest))
        // Đúng ngày 1: còn chuyến mới thì kéo tiếp; kéo không còn gì mới thì đủ.
        val s3 = s1 + mapOf("LT0C" to "2026-11-01")
        assertFalse(DcLogic.progress(s3, 1, null).done)
        assertTrue(DcLogic.progress(s3, 0, null).done)
        // Mốc anh chọn (đầu tháng 10) khi đang quét tháng 11.
        assertEquals("2026-10-01", DcLogic.rangeStart("2026-11-29", "2026-10-01"))
        assertEquals("2026-11-01", DcLogic.rangeStart("2026-11-29", "2026-08-01"))
        assertEquals("2026-11-01", DcLogic.rangeStart("2026-11-29", "2026-12-01"))
        assertEquals("2025-12-01", DcLogic.rangeStart("2026-01-05", "2025-12-01"))
    }
}
