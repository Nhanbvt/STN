import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_nhap/spx_parser.dart';

/// Chữ giả lập từ ảnh Line Haul (danh sách, 2 trạm + 3 trạm, tên bị cắt).
const listScreen = '''
Line Haul
Chuyến xe
Mã tiếp nhận
Cần giao (1)
Đã giao hàng (303)
2 Trạm
2026-11-23
LT0QBN53PSX42
02:30
04:48
BD B Mega SOC
50-HCM Thu Duc/
Linh Trung Hub
2 Trạm
2026-11-22
LT1QBM546LEW1
20:00
21:13
22:56
51-HCM Go Vap/Pham …
51-HCM Go Vap/Phuon…
HCM Mega SOC
3 Trạm
2026-11-22
LT0QBM53NHFI2
19:30
21:50
BD B Mega SOC
51-HCM D12/Dong
Hung Thuan Hub
2 Trạm
''';

/// Ảnh "Thông tin nhiệm vụ" của thẻ 3 trạm (không có mã trip).
const detailScreen = '''
Thông tin nhiệm vụ
Đã giao hàng
22:19
22-11-2026
1
51-HCM Go Vap/Pham Van Chieu …
2
51-HCM Go Vap/Phuong 5 Hub
3
HCM Mega SOC
''';

/// Mẫu 2 trạm ban đầu (LT0…, ngày 29/11).
const twoStopScreen = '''
Line Haul
Chuyến xe
29/11/2026
LT0QBT545OZZ2
10:00
BD B Mega SOC
12:20
51-HCM D12/Nguyen Van Qua Hub
2 Trạm
30/11/2026
LT0QBU5481RL1
14:00
D2 Hub
18:20
BD B Mega SOC
2 Trạm
''';

void main() {
  test('mã LT0 và LT1 đều nhận, không phụ thuộc độ dài tối thiểu cũ', () {
    expect(tripCodeOf('LT0QBT545OZZ2'), 'LT0QBT545OZZ2');
    expect(tripCodeOf('lt1qbm546lew1'), 'LT1QBM546LEW1');
    expect(tripCodeOf('mã LT0QBN53PSX42 copy'), 'LT0QBN53PSX42');
    expect(tripCodeRe.hasMatch('LT1QBM546LEW1'), isTrue);
  });

  test('danh sách Line Haul: 2 trạm + 3 trạm, ngày ISO, tên bị cắt và xuống dòng', () {
    final ts = parseSpxScreen(listScreen, now: DateTime(2026, 11, 30));
    expect(ts.map((t) => t.code).toList(), ['LT0QBN53PSX42', 'LT1QBM546LEW1', 'LT0QBM53NHFI2']);

    final a = ts[0];
    expect(a.date, '2026-11-23');
    expect(a.stations, '2 Trạm');
    expect(a.ghepCount, 0);
    expect(a.stops.length, 2);
    expect(a.depTime, '02:30');
    expect(a.depPlace, 'BD B Mega SOC');
    expect(a.arrTime, '04:48');
    expect(a.arrPlace, '50-HCM Thu Duc/Linh Trung Hub');

    final b = ts[1];
    expect(b.date, '2026-11-22');
    expect(b.stations, '3 Trạm');
    expect(b.ghepCount, 1);
    expect(b.stops.map((s) => '${s.time} ${s.name}').toList(), [
      '20:00 51-HCM Go Vap/Pham …',
      '21:13 51-HCM Go Vap/Phuon…',
      '22:56 HCM Mega SOC',
    ]);
    expect(b.routeText, '51-HCM Go Vap/Pham … → 51-HCM Go Vap/Phuon… → HCM Mega SOC');

    final c = ts[2];
    expect(c.date, '2026-11-22');
    expect(c.depTime, '19:30');
    expect(c.depPlace, 'BD B Mega SOC');
    expect(c.arrTime, '21:50');
    expect(c.arrPlace, '51-HCM D12/Dong Hung Thuan Hub');
  });

  test('mẫu 2 trạm ban đầu (ngày DMY, mã LT0)', () {
    final ts = parseSpxScreen(twoStopScreen, now: DateTime(2026, 11, 30));
    expect(ts.length, 2);
    expect(ts[0].code, 'LT0QBT545OZZ2');
    expect(ts[0].date, '2026-11-29');
    expect(ts[0].depTime, '10:00');
    expect(ts[0].depPlace, 'BD B Mega SOC');
    expect(ts[0].arrTime, '12:20');
    expect(ts[0].arrPlace, '51-HCM D12/Nguyen Van Qua Hub');
    expect(ts[0].ghepCount, 0);
    expect(ts[1].code, 'LT0QBU5481RL1');
    expect(ts[1].date, '2026-11-30');
    expect(ts[1].depPlace, 'D2 Hub');
    expect(ts[1].arrPlace, 'BD B Mega SOC');
    expect(formatSpxNote(ts[0].code, ts[0].stops), 'LT0QBT545OZZ2 · 10:00–12:20');
  });

  test('màn Thông tin nhiệm vụ: tên đủ hơn, không có mã, có ngày giao', () {
    expect(isMissionDetail(detailScreen), isTrue);
    expect(isMissionDetail(listScreen), isFalse);
    final d = parseSpxMissionDetail(detailScreen);
    expect(d, isNotNull);
    expect(d!.names, [
      '51-HCM Go Vap/Pham Van Chieu …',
      '51-HCM Go Vap/Phuong 5 Hub',
      'HCM Mega SOC',
    ]);
    expect(d.deliveredTime, '22:19');
    expect(d.deliveredDate, '2026-11-22');
    expect(tripCodeOf(detailScreen), isNull);
  });

  test('nâng tên bị cắt khi ghép màn chi tiết', () {
    final list = parseSpxScreen(listScreen, now: DateTime(2026, 11, 30));
    final three = list.firstWhere((t) => t.code == 'LT1QBM546LEW1');
    final detail = parseSpxMissionDetail(detailScreen)!;
    final merged = mergeStopsWithDetail(three.stops, detail.names);
    expect(merged[0].name, '51-HCM Go Vap/Pham Van Chieu …');
    expect(merged[1].name, '51-HCM Go Vap/Phuong 5 Hub');
    expect(merged[2].name, 'HCM Mega SOC');
    expect(merged[0].time, '20:00');
    expect(merged[1].time, '21:13');
    expect(merged[2].time, '22:56');
    expect(upgradePlaceName('51-HCM Go Vap/Pham …', '51-HCM Go Vap/Pham Van Chieu …'), '51-HCM Go Vap/Pham Van Chieu …');
  });

  test('giờ và nơi trên cùng dòng vẫn đọc được', () {
    const t = '''
Line Haul
Chuyến xe
2026-11-29 LT0QBT545OZZ2
10:00 BD B Mega SOC
12:20 51-HCM D12/Nguyen Van Qua Hub
2 Trạm
''';
    final ts = parseSpxScreen(t, now: DateTime(2026, 11, 30));
    expect(ts, hasLength(1));
    expect(ts.first.depPlace, 'BD B Mega SOC');
    expect(ts.first.arrPlace, '51-HCM D12/Nguyen Van Qua Hub');
  });

  test('thiếu nơi đi/đến thì bỏ qua thẻ', () {
    final ts = parseSpxScreen('Line Haul\nChuyến xe\nLT0QBT545OZZ2\n10:00\n', now: DateTime(2026, 11, 30));
    expect(ts, isEmpty);
  });

  /// Thẻ thật trên tab Cần giao (1), 17:16 ngày 30/11/2026:
  /// 2026-11-30, LT0QBU5481RL1, 14:00 50-HCM D2 Hub → 18:20 BD B Mega SOC, 2 Trạm.
  const canGiaoCardOneLine = '''
Cần giao (1)
2026-11-30
LT0QBU5481RL1
14:00 50-HCM D2 Hub → 18:20 BD B Mega SOC
2 Trạm
''';

  const canGiaoCardTimesFirst = '''
Cần giao (1)
2026-11-30
LT0QBU5481RL1
14:00
18:20
50-HCM D2 Hub
BD B Mega SOC
2 Trạm
''';

  const canGiaoCardInterleave = '''
Cần giao (1)
2026-11-30
LT0QBU5481RL1
14:00
50-HCM D2 Hub
18:20
BD B Mega SOC
2 Trạm
''';

  void expectCanGiaoCard(List<SpxParsedTrip> ts) {
    expect(ts, hasLength(1));
    final t = ts.single;
    expect(t.code, 'LT0QBU5481RL1');
    expect(t.date, '2026-11-30');
    expect(t.depTime, '14:00');
    expect(t.depPlace, '50-HCM D2 Hub');
    expect(t.arrTime, '18:20');
    expect(t.arrPlace, 'BD B Mega SOC');
    expect(t.stations, '2 Trạm');
    expect(t.isIncomplete, isFalse);
    expect(t.stops.length, 2);
  }

  test('thẻ Cần giao LT0QBU5481RL1: một dòng giờ-nơi-mũi tên', () {
    expect(isLineHaulList(canGiaoCardOneLine), isTrue, reason: 'không được loại tab Cần giao');
    expect(looksLikeLineHaul(canGiaoCardOneLine), isTrue);
    expectCanGiaoCard(parseSpxScreen(canGiaoCardOneLine, now: DateTime(2026, 11, 30)));
  });

  test('thẻ Cần giao LT0QBU5481RL1: tất cả giờ rồi tất cả nơi', () {
    expectCanGiaoCard(parseSpxScreen(canGiaoCardTimesFirst, now: DateTime(2026, 11, 30)));
  });

  test('thẻ Cần giao LT0QBU5481RL1: xen kẽ giờ và nơi', () {
    expectCanGiaoCard(parseSpxScreen(canGiaoCardInterleave, now: DateTime(2026, 11, 30)));
  });

  test('màn chỉ có tab Cần giao, không có chữ Line Haul / Chuyến xe, vẫn là danh sách', () {
    const text = '''
Cần giao (1)
2026-11-30
LT0QBU5481RL1
14:00
18:20
50-HCM D2 Hub
BD B Mega SOC
2 Trạm
''';
    expect(text.contains('Line Haul'), isFalse);
    expect(text.contains('Chuyến xe'), isFalse);
    expect(isLineHaulList(text), isTrue);
  });
}
