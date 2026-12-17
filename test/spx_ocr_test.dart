import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_nhap/spx_ocr.dart';
import 'package:so_thu_nhap/spx_parser.dart';

// Ảnh chụp tab Đã giao hàng trên iPhone (946x2048), toạ độ theo pixel như Vision trả về từng dòng.
const _W = 946.0, _H = 2048.0;
Map<String, Object> _b(String t, double x, double y, double w, double h) =>
    {'t': t, 'x': x / _W, 'y': y / _H, 'w': w / _W, 'h': h / _H};

final _delivered = [
  _b('Line Haul', 199, 135, 140, 40),
  _b('Chuyến xe', 160, 237, 152, 38),
  _b('Mã tiếp nhận', 615, 237, 190, 38),
  _b('Cần giao (0)', 170, 346, 158, 32),
  _b('Đã giao hàng (277)', 570, 346, 250, 32),
  _b('2026-12-16', 65, 478, 155, 32),
  _b('LTOQCG55OCA25', 250, 478, 268, 32), // Live Text đọc số 0 thành chữ O
  _b('14:00', 102, 570, 106, 45),
  _b('20:00', 534, 570, 110, 45),
  _b('63-BDG Warehouse', 56, 648, 330, 38),
  _b('52-HCM SDD-01 Hub', 488, 648, 358, 38),
  _b('Inbound 02', 56, 703, 186, 38),
  _b('2 Tram', 56, 822, 100, 34), // không dấu
  _b('2026-12-16', 65, 942, 155, 32),
  _b('LT0QCG55N4PP1', 250, 942, 260, 32),
  _b('19:30', 102, 1034, 106, 45),
  _b('23:36', 534, 1034, 110, 45),
  _b('BD B Mega SOC', 56, 1112, 266, 38),
  _b('51-HCM D9/Phu Huu', 488, 1112, 345, 38),
  _b('Hub', 488, 1167, 66, 38),
  _b('2 Trạm', 56, 1285, 100, 34),
  _b('2026-12-15', 65, 1405, 155, 32),
  _b('LT0QCF55L1A37', 250, 1405, 245, 32),
  _b('14:00', 102, 1498, 106, 45),
  _b('20:00', 534, 1498, 110, 45),
  _b('63-BDG Warehouse', 56, 1577, 330, 38),
  _b('52-HCM SDD-01 Hub', 488, 1577, 358, 38),
  _b('Inbound 02', 56, 1632, 186, 38),
  _b('2 Trạm', 56, 1750, 100, 34),
  _b('2026-12-15', 65, 1868, 155, 32),
  _b('LT0QCF55JTLM1', 250, 1868, 252, 32),
];

void main() {
  test('dựng lại chữ theo cột như Android, sửa LTO→LT0 và Tram→Trạm', () {
    final text = layoutOcr(parseOcrBoxes(jsonEncode(_delivered)));
    expect(text, contains('2026-12-16\nLT0QCG55OCA25\n14:00\n20:00\n63-BDG Warehouse Inbound 02\n52-HCM SDD-01 Hub\n2 Trạm\n'));
    expect(text, contains('51-HCM D9/Phu Huu Hub'));
    expect(isLineHaulList(text), isTrue);

    final trips = parseSpxScreen(text, now: DateTime(2026, 12, 17, 9, 46));
    final byCode = {for (final t in trips) t.code: t};
    final a = byCode['LT0QCG55OCA25']!;
    expect(a.date, '2026-12-16');
    expect([for (final s in a.stops) '${s.time} ${s.name}'], ['14:00 63-BDG Warehouse Inbound 02', '20:00 52-HCM SDD-01 Hub']);
    final b = byCode['LT0QCG55N4PP1']!;
    expect([for (final s in b.stops) '${s.time} ${s.name}'], ['19:30 BD B Mega SOC', '23:36 51-HCM D9/Phu Huu Hub']);
    expect(byCode['LT0QCF55L1A37']!.date, '2026-12-15');
  });

  test('tab Đã giao hàng → mở Đối chiếu; Cần giao có chuyến hôm nay → Chuyến chờ', () {
    final now = DateTime(2026, 12, 17, 9, 46);
    final text = layoutOcr(parseOcrBoxes(jsonEncode(_delivered)));
    expect(spxLooksDelivered(text, now: now), isTrue);

    const canGiao = 'Line Haul\nChuyến xe\nCần giao (1)\nĐã giao hàng (277)\n2026-12-17\nLT0QCH55AAAA1\n14:00\n20:00\n63-BDG Warehouse Inbound 02\n52-HCM SDD-01 Hub\n2 Trạm\n';
    expect(spxLooksDelivered(canGiao, now: now), isFalse);
  });

  test('normalizeOcrText không đụng mã LT1…', () {
    expect(normalizeOcrText('LT1QBM546NEW01'), 'LT1QBM546NEW01');
    expect(normalizeOcrText('LTOQBM546NEW01'), 'LT0QBM546NEW01');
  });

  test('mã đọc nhầm O/0 được đưa về mã đã có trong sổ', () {
    // Sổ có LT0QCG55OCA25 (chữ O); Vision đọc thành LT0QCG550CA25 (số 0).
    const text = '2026-12-16\nLT0QCG550CA25\n14:00\n20:00\n63-BDG Warehouse Inbound 02\n52-HCM SDD-01 Hub\n2 Trạm\n';
    final out = canonicalizeOcrCodes(text, [
      ['LT0QCG55OCA25 · 14:00–20:00', 'LT0QCG55N4PP1'].map((n) => tripCodeOf(n)!),
      <String>[],
    ]);
    expect(out, contains('LT0QCG55OCA25'));
    expect(out, isNot(contains('LT0QCG550CA25')));
    expect(ocrCodeKey('LT0QCG55OCA25'), ocrCodeKey('LT0QCG550CA25'));
    // Mã chưa có ở đâu thì giữ nguyên.
    expect(canonicalizeOcrCodes('LT0QCH55AAAA1\n', [<String>[]]), 'LT0QCH55AAAA1\n');
    // Đúng mã rồi thì không đổi.
    expect(canonicalizeOcrCodes('LT0QCG55OCA25\n', [['LT0QCG55OCA25']]), 'LT0QCG55OCA25\n');
  });
}
