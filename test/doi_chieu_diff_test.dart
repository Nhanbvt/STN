import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/doi_chieu.dart';
import 'package:so_thu_nhap/doi_chieu_page.dart';

// Mã giả (không phải dữ liệu thật).
Trip so(String code, String date, {int price = 176640, int? id, String from = 'BD B Mega SOC', String to = 'HCM D12 Hub'}) =>
    Trip(id: id, date: date, route: 'Nội Thành', from: [from], to: [to], price: price, note: code.isEmpty ? '' : '$code · 10:00–12:00', vehicle: vehicles[0]);

const kScans = [
  SpxScan(code: 'LT0DIFFTEST0001', cardDate: '2026-11-10', depPlace: 'BD B Mega SOC', arrPlace: 'HCM D12 Hub'),
  SpxScan(code: 'LT0DIFFTEST0002', cardDate: '2026-11-12', depPlace: 'GV Hub', arrPlace: 'BD A Mega SOC'),
  SpxScan(code: 'LT0DIFFTEST0003', cardDate: '2026-11-20', depPlace: 'BD B Mega SOC', arrPlace: 'D2 Hub'),
  SpxScan(code: 'LT0DIFFTEST0005', cardDate: '2026-11-25', depPlace: 'X Hub', arrPlace: 'Y Hub'),
];

List<Trip> soTrips() => [
      so('LT0DIFFTEST0001', '2026-11-10', id: 1),
      so('LT0DIFFTEST0009', '2026-11-15', id: 2, price: 250000, from: 'Q7 Hub', to: 'BD B Mega SOC'), // sổ có, Đã giao không có
      so('LT0DIFFTEST0O03', '2026-11-20', id: 3), // gõ sai O/0
      so('LT0DIFFTEST0077', '2026-11-28', id: 4), // ngoài khoảng đã quét (sau 25/11)
    ];

class _Src extends DoiChieuSource {
  @override
  Future<List<SpxScan>> scans() async => kScans;
  @override
  Future<List<Trip>> trips() async => soTrips();
  @override
  Future<List<DateFix>> fixes() async => [];
  @override
  Future<int> ingest() async => 0;
  @override
  Future<List<TripSyncLog>> syncs() async => [];
}

void main() {
  test('hai danh sách lệch: so mã trước, chỉ trong khoảng đã quét, gõ sai ở cả hai bên', () {
    final r = doiChieu('2026-11', kScans, soTrips());
    final d = diffLists(r);
    expect(d.soCo.map((e) => e.code), ['LT0DIFFTEST0009', 'LT0DIFFTEST0O03']);
    expect(d.soCo.first.from, 'Q7 Hub');
    expect(d.soCo.first.price, 250000);
    expect(d.soCo.last.hint, contains('LT0DIFFTEST0003'));
    expect(d.daGiaoCo.map((e) => e.code), ['LT0DIFFTEST0002', 'LT0DIFFTEST0003', 'LT0DIFFTEST0005']);
    expect(d.daGiaoCo.first.price, isNull);
    expect(d.daGiaoCo.first.to, 'BD A Mega SOC');
    expect(d.daGiaoCo.map((e) => e.code), isNot(contains('LT0DIFFTEST0077')));
  });

  test('thống kê: app Tài xế quét được, STN đã lưu cùng khoảng ngày, khớp mã, lệch hai bên', () {
    final r = doiChieu('2026-11', kScans, soTrips());
    final st = scanStats(r, soTrips());
    expect([st.from, st.to], ['2026-11-10', '2026-11-25']);
    expect([st.spx, st.so, st.khopMa, st.soOnly, st.daGiaoOnly], [4, 3, 1, 2, 3]);
    expect(soDayCounts(soTrips())['2026-11-15'], 1);
  });

  testWidgets('màn Đối chiếu: thẻ thống kê ở đầu', (t) async {
    await t.binding.setSurfaceSize(const Size(420, 3200));
    await t.pumpWidget(MaterialApp(home: DoiChieuPage(source: _Src(), initialMonth: DateTime(2026, 11))));
    await t.pumpAndSettle();
    expect(find.text('Thống kê 10/11–25/11'), findsOneWidget);
    String v(String k) => (t.widget(find.byKey(ValueKey('dc-stat-$k'))) as Text).data!;
    expect([v('spx'), v('so'), v('khop'), v('so-only'), v('dg-only')], ['4', '3', '1', '2', '3']);
    expect(t.getTopLeft(find.byKey(const ValueKey('dc-stats'))).dy < t.getTopLeft(find.byKey(const ValueKey('dc-rescan'))).dy, isTrue);
    await t.binding.setSurfaceSize(null);
  });

  testWidgets('màn Đối chiếu: 2 danh sách có tổng, nút copy cạnh nút X', (t) async {
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    await t.binding.setSurfaceSize(const Size(420, 3200));
    await t.pumpWidget(MaterialApp(home: DoiChieuPage(source: _Src(), initialMonth: DateTime(2026, 11))));
    await t.pumpAndSettle();
    expect(find.text('Sổ có, Đã giao không có'), findsOneWidget);
    expect(find.text('Đã giao có, Sổ không có'), findsOneWidget);
    final row = find.byKey(const ValueKey('dc-diff-so-LT0DIFFTEST0009'));
    expect(row, findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('Q7 Hub → BD B Mega SOC')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.textContaining('250.000 đ')), findsOneWidget);
    // copy nằm ngay trước X
    final c = t.getTopLeft(find.byKey(const ValueKey('dc-copy-so-LT0DIFFTEST0009')));
    final x = t.getTopLeft(find.byKey(const ValueKey('dc-hide-so-LT0DIFFTEST0009')));
    expect((c.dy - x.dy).abs() < 2 && c.dx < x.dx, isTrue);
    await t.tap(find.byKey(const ValueKey('dc-copy-dg-LT0DIFFTEST0002')));
    await t.pump();
    expect(copied, 'LT0DIFFTEST0002');
    expect(find.text('Đã copy LT0DIFFTEST0002'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 2));
    await t.tap(find.byKey(const ValueKey('dc-hide-so-LT0DIFFTEST0009')));
    await t.pumpAndSettle();
    expect(row, findsNothing);
    expect(find.text('Đã dò xong 1 chuyến'), findsOneWidget);
    await t.tap(find.text('Hiện lại'));
    await t.pumpAndSettle();
    expect(row, findsOneWidget);
    await t.binding.setSurfaceSize(null);
  });
}
