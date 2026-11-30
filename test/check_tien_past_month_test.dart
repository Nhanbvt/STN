import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/activation_core.dart';
import 'package:so_thu_nhap/check_tien_lock.dart';
import 'package:so_thu_nhap/check_tien_models.dart';
import 'package:so_thu_nhap/check_tien_page.dart';
import 'package:so_thu_nhap/db.dart';

// Dữ liệu giả. Ngày 1/12: tháng 11 vẫn kiểm tra trực tiếp được nếu trang công ty còn dữ liệu.
void main() {
  late Directory dir;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('stn_past_');
    await databaseFactory.setDatabasesPath(dir.path);
    await DB.init();
  });
  tearDown(() async {
    await DB.db.close();
    dir.deleteSync(recursive: true);
  });

  Future<CheckTienLock> unlocked() async {
    final l = CheckTienLock(
      secure: MemoryCheckTienStore(),
      boot: MemoryCheckTienStore()..data[kCheckTienBootKey] = '1',
      now: () => DateTime(2026, 12, 1, 9),
    );
    final msg = await l.tryActivate(compressedPubKeyFromDeviceCode(await l.deviceCode()));
    expect(msg, isNull);
    return l;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(WidgetTester tester, CheckTienLock l, Future<CompanyReport> Function(String, DateTime, String) f) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: CheckTienPage(lock: l, fetcher: f, now: () => DateTime(2026, 12, 1, 9))));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'tai.xe@example.com');
    await tester.tap(find.byIcon(Icons.chevron_left));
    await settle(tester);
    expect(find.text('Tháng 11/2026'), findsOneWidget);
    expect(find.text('Kiểm tra'), findsOneWidget);
  }

  testWidgets('tháng trước vẫn kiểm tra trực tiếp, chỉ giữ chuyến của tháng đang chọn', (tester) async {
    final l = await tester.runAsync(unlocked);
    DateTime? asked;
    await open(tester, l!, (u, m, e) async {
      asked = m;
      return const CompanyReport(trips: [
        CompanyTrip(code: 'LT0AAAAAAAAAA1', date: '2026-11-29', fee: 100000),
        CompanyTrip(code: 'LT0AAAAAAAAAA2', date: '2026-11-30', fee: 100000),
        CompanyTrip(code: 'LT0AAAAAAAAAA3', date: '2026-12-01', fee: 100000),
      ], totals: CompanyTotals());
    });
    await tester.tap(find.text('Kiểm tra'));
    await settle(tester);
    expect(asked, DateTime(2026, 11));
    expect(find.textContaining('Chỉ so 2 chuyến của tháng 11/2026'), findsOneWidget);
    expect(find.textContaining('/2 trip khớp'), findsOneWidget);
    expect(find.textContaining('chỉ xem được bản đã lưu'), findsNothing);
  });

  testWidgets('trang không còn chuyến tháng đó → nói rõ, dùng bản lưu nếu có', (tester) async {
    final l = await tester.runAsync(unlocked);
    await open(tester, l!, (u, m, e) async => const CompanyReport(trips: [
          CompanyTrip(code: 'LT0AAAAAAAAAA3', date: '2026-12-01', fee: 100000),
        ], totals: CompanyTotals()));
    await tester.tap(find.text('Kiểm tra'));
    await settle(tester);
    expect(find.textContaining('Trang công ty không còn chuyến tháng 11/2026'), findsOneWidget);
    expect(find.textContaining('chưa có bản lưu'), findsOneWidget);
  });
}
