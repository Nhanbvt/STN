import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/op_calendar.dart';
import 'package:so_thu_nhap/updater.dart';

void main() {
  test('payroll & price', () {
    expect(Band(vehicle: vehicles[0], route: 'Nội Thành', label: '0-15', basePrice: 56000).price, 71680);
    final ts = [for (var d = 1; d <= 28; d++) ...[Trip(date: '2026-10-${d.toString().padLeft(2, '0')}', route: 'x', from: ['a'], to: ['b'], vehicle: vehicles[0], price: 100), Trip(date: '2026-10-${d.toString().padLeft(2, '0')}', route: 'x', from: ['a'], to: ['b'], vehicle: vehicles[0])]];
    ts.add(Trip(date: '2026-10-29', route: 'x', from: ['a'], to: ['b'], vehicle: vehicles[0]));
    final p = Payroll.of(ts);
    expect(p.cong, 28.5);
    expect(p.congChuan, 27); // tháng 10 có 31 ngày
    expect(p.luong, 5310000);
    expect(p.tangCa, (1.5 * 5310000 / 27 * 2).round());
  });
  test('version compare', () {
    expect(compareVersions('1.0.12', '1.0.9'), 1);
    expect(compareVersions('v1.0.6', '1.0.6'), 0);
    expect(compareVersions('1.0.5', '1.0.6'), -1);
  });

  testWidgets('chạm thường không đổi ngày lễ; nhấn giữ mới hỏi xác nhận', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: CalendarPage(trips: const <Trip>[], month: DateTime(2026, 11), testOverrides: const {}, today: DateTime(2026, 11, 14))));
    await tester.pumpAndSettle();
    expect(find.text('Lễ'), findsOneWidget); // 24/11
    expect(find.textContaining('Ngày lễ: 0'), findsOneWidget);
    expect(find.textContaining('Đã có: 0 công'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cal-2026-11-20')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Lễ'), findsOneWidget);

    await tester.longPress(find.byKey(const ValueKey('cal-2026-11-20')));
    await tester.pumpAndSettle();
    expect(find.text('ĐẶT LÀ NGÀY LỄ'), findsOneWidget);
    await tester.tap(find.text('HUỶ'));
    await tester.pumpAndSettle();
    expect(find.text('Lễ'), findsOneWidget);

    await tester.longPress(find.byKey(const ValueKey('cal-2026-11-20')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ĐẶT LÀ NGÀY LỄ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Đã đặt'), findsOneWidget);
    expect(find.text('Lễ'), findsNWidgets(2));
  });

  testWidgets('ô lễ tương lai chỉ hiện chữ Lễ, không số công', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ts = [Trip(date: '2026-11-24', route: 'Nội Vùng', from: ['A'], to: ['B'], vehicle: vehicles[0], price: 150000)];
    await tester.pumpWidget(MaterialApp(home: CalendarPage(trips: ts, month: DateTime(2026, 11), testOverrides: const {}, today: DateTime(2026, 11, 14))));
    await tester.pumpAndSettle();
    expect(find.text('Lễ 3c'), findsNothing);
    expect(find.text('Lễ'), findsOneWidget);
    // Đã có vẫn tính chuyến lễ tương lai (đi làm).
    expect(find.textContaining('Ngày lễ: 1'), findsOneWidget);
    expect(find.textContaining('Đã có: 3 công'), findsOneWidget);
  });
}
