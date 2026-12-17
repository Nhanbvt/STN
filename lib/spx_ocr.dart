import 'dart:convert';
import 'spx_parser.dart';

/// Một dòng chữ iPhone (Vision) đọc được trên ảnh chụp màn hình SPX.
/// Toạ độ chuẩn hoá 0..1, gốc ở góc trên trái.
class OcrBox {
  final String t;
  final double x, y, w, h;
  const OcrBox(this.t, this.x, this.y, this.w, this.h);
  double get cy => y + h / 2;
}

List<OcrBox> parseOcrBoxes(String json) {
  try {
    final raw = jsonDecode(json);
    if (raw is! List) return const [];
    double d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return [
      for (final e in raw)
        if (e is Map && '${e['t'] ?? ''}'.trim().isNotEmpty)
          OcrBox('${e['t']}'.trim(), d(e['x']), d(e['y']), d(e['w']), d(e['h'])),
    ];
  } catch (_) {
    return const [];
  }
}

/// Sửa lỗi đọc ảnh hay gặp: "LTO…" → "LT0…", chữ không dấu → có dấu như app SPX.
String normalizeOcrText(String s) {
  var t = s.replaceAllMapped(RegExp(r'\bL[T7]([OoQD])([0-9A-Z]{10,})\b'), (m) => 'LT0${m[2]}');
  t = t.replaceAllMapped(RegExp(r'\b(\d+)\s*Tr[aạáàả]m\b', caseSensitive: false), (m) => '${m[1]} Trạm');
  t = t.replaceAll(RegExp(r'\bCan giao\b', caseSensitive: false), 'Cần giao');
  t = t.replaceAll(RegExp(r'\bDa giao hang\b', caseSensitive: false), 'Đã giao hàng');
  t = t.replaceAll(RegExp(r'\bChuyen xe\b', caseSensitive: false), 'Chuyến xe');
  return t;
}

bool _isHeader(List<OcrBox> row) =>
    row.any((b) => tripCodeRe.hasMatch(b.t) || (dateYmdRe.hasMatch(b.t) && !timeRe.hasMatch(b.t)));

/// Dựng lại chữ theo thứ tự giống Android (AccessibilityService):
/// mỗi thẻ: ngày, mã, tất cả giờ, rồi từng cột nơi (dòng xuống hàng được nối lại), rồi "N Trạm".
/// Live Text đọc theo hàng ngang nên "14:00 20:00" / "hub trái hub phải" bị dính; ở đây tách theo cột.
String layoutOcr(List<OcrBox> input) {
  final boxes = [
    for (final b in input)
      if (RegExp(r'[0-9A-Za-zÀ-ỹ]').hasMatch(b.t)) OcrBox(normalizeOcrText(b.t), b.x, b.y, b.w, b.h),
  ]..sort((a, b) => a.cy.compareTo(b.cy));

  // Gom thành hàng theo tâm dọc.
  final rows = <List<OcrBox>>[];
  for (final b in boxes) {
    if (rows.isNotEmpty) {
      final r = rows.last;
      final rcy = r.map((e) => e.cy).reduce((a, c) => a + c) / r.length;
      final rh = r.map((e) => e.h).reduce((a, c) => a < c ? a : c);
      final tol = (b.h < rh ? b.h : rh) * 0.5;
      if ((b.cy - rcy).abs() <= tol) {
        r.add(b);
        continue;
      }
    }
    rows.add([b]);
  }
  for (final r in rows) {
    r.sort((a, b) => a.x.compareTo(b.x));
  }

  final out = <String>[];
  final body = <OcrBox>[];
  final order = <OcrBox, int>{};
  var inCard = false;

  void flush() {
    if (body.isEmpty) return;
    final times = body.where((b) => timeRe.hasMatch(b.t)).toList()
      ..sort((a, b) {
        final c = order[a]!.compareTo(order[b]!);
        return c != 0 ? c : a.x.compareTo(b.x);
      });
    final st = body.where((b) => !timeRe.hasMatch(b.t) && stationsRe.hasMatch(b.t)).toList();
    final rest = body.where((b) => !timeRe.hasMatch(b.t) && !stationsRe.hasMatch(b.t)).toList()
      ..sort((a, b) => a.x.compareTo(b.x));
    // Cột theo mép trái.
    final cols = <List<OcrBox>>[];
    for (final b in rest) {
      final hit = cols.where((c) => (c.first.x - b.x).abs() < 0.08);
      if (hit.isNotEmpty) {
        hit.first.add(b);
      } else {
        cols.add([b]);
      }
    }
    cols.sort((a, b) => a.first.x.compareTo(b.first.x));
    for (final b in times) {
      out.add(b.t);
    }
    for (final c in cols) {
      c.sort((a, b) => a.y.compareTo(b.y));
      String? cur;
      OcrBox? prev;
      for (final b in c) {
        final gap = prev == null ? 1.0 : b.y - (prev.y + prev.h);
        if (cur != null && prev != null && gap < prev.h * 0.9) {
          cur = cur.endsWith('/') ? '$cur${b.t}' : '$cur ${b.t}';
        } else {
          if (cur != null) out.add(cur);
          cur = b.t;
        }
        prev = b;
      }
      if (cur != null) out.add(cur);
    }
    for (final b in st) {
      out.add(b.t);
    }
    body.clear();
  }

  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (_isHeader(row)) {
      flush();
      for (final b in row) {
        out.add(b.t);
      }
      inCard = true;
    } else if (!inCard) {
      for (final b in row) {
        out.add(b.t);
      }
    } else {
      for (final b in row) {
        order[b] = i;
      }
      body.addAll(row);
    }
  }
  flush();
  return '${out.join('\n')}\n';
}

/// Khoá so mã khi đọc ảnh: Vision hay nhầm chữ O với số 0, chữ I với số 1.
String ocrCodeKey(String code) => code.trim().toUpperCase().replaceAll('O', '0').replaceAll('I', '1');

/// Đổi mã đọc từ ảnh về mã đã biết (sổ, chuyến chờ, thẻ đã quét) khi chỉ khác nhau O/0, I/1.
/// [known] xếp theo ưu tiên: mã trong sổ trước. Mơ hồ (một khoá ứng với 2 mã khác nhau cùng mức) thì giữ nguyên.
String canonicalizeOcrCodes(String text, List<Iterable<String>> known) {
  final maps = [
    for (final group in known)
      () {
        final m = <String, Set<String>>{};
        for (final c in group) {
          final u = c.trim().toUpperCase();
          if (u.isEmpty) continue;
          m.putIfAbsent(ocrCodeKey(u), () => {}).add(u);
        }
        return m;
      }()
  ];
  return text.replaceAllMapped(tripCodeRe, (mt) {
    final raw = mt.group(0)!.toUpperCase();
    final k = ocrCodeKey(raw);
    for (final m in maps) {
      final hit = m[k];
      if (hit == null) continue;
      if (hit.contains(raw)) return raw;
      if (hit.length == 1) return hit.single;
      return raw;
    }
    return raw;
  });
}

/// Màn đang ở tab Đã giao hàng (giống DcLogic.looksDelivered bên Android: có thẻ ngày trước hôm nay),
/// hoặc Cần giao đang trống.
bool spxLooksDelivered(String text, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  if (RegExp(r'Cần giao\s*\(0\)').hasMatch(text)) return true;
  try {
    return parseSpxScreen(text, now: n).any((t) => !t.dateGuessed && t.date.compareTo(today) < 0);
  } catch (_) {
    return false;
  }
}
