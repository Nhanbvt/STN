import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/activation_core.dart';
import 'package:so_thu_nhap/check_tien_lock.dart';
import 'package:so_thu_nhap/check_tien_page.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/main.dart';

void main() {
  late Directory dir;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('stn_lockui_');
    await databaseFactory.setDatabasesPath(dir.path);
    await DB.init();
  });
  tearDown(() async {
    await DB.db.close();
    dir.deleteSync(recursive: true);
  });

  CheckTienLock lock() => CheckTienLock(
        secure: MemoryCheckTienStore(),
        boot: MemoryCheckTienStore()..data[kCheckTienBootKey] = '1',
        now: () => DateTime(2026, 11, 30, 17),
      );

  testWidgets('chưa kích hoạt: chỉ mã máy, nút sao chép và ô nhập mã', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final l = lock();
    final code = await l.deviceCode();
    await tester.pumpWidget(MaterialApp(home: CheckTienPage(lock: l, fetcher: (u, m, e) async => throw StateError('no fetch'))));
    await tester.pumpAndSettle();

    expect(find.text('Mã máy'), findsOneWidget);
    expect(find.text(code), findsOneWidget);
    expect(find.text('Mã kích hoạt'), findsOneWidget);
    expect(find.text('Kích hoạt'), findsOneWidget);
    expect(find.text('Kiểm tra'), findsNothing);
    expect(find.text('Email tài xế'), findsNothing);
    expect(find.textContaining('Tháng lương'), findsNothing);
    expect(find.textContaining('Link báo cáo'), findsNothing);
    expect(find.byIcon(Icons.settings_outlined), findsNothing);
    expect(find.textContaining('271192'), findsNothing);
    expect(find.textContaining('private'), findsNothing);
    expect(find.textContaining('Khoá riêng'), findsNothing);
  });

  testWidgets('sai mã hiện "Mã kích hoạt không đúng"; đúng thì vào được màn chính', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final l = lock();
    final code = await l.deviceCode();
    await tester.pumpWidget(MaterialApp(home: CheckTienPage(lock: l, fetcher: (u, m, e) async => throw StateError('no fetch'))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '02aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
    await tester.tap(find.text('Kích hoạt'));
    await tester.pumpAndSettle();
    expect(find.text('Mã kích hoạt không đúng'), findsOneWidget);
    expect(find.text('Kiểm tra'), findsNothing);

    await tester.enterText(find.byType(TextField), compressedPubKeyFromDeviceCode(code));
    await tester.tap(find.text('Kích hoạt'));
    await tester.pumpAndSettle();
    expect(find.text('Mã kích hoạt không đúng'), findsNothing);
    expect(find.text('Kiểm tra'), findsOneWidget);
    expect(find.text('Email tài xế'), findsOneWidget);
    expect(find.textContaining('Đã mở đến'), findsOneWidget);
  });

  testWidgets('trang chủ và menu có lối vào Check tiền', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Home(debugSkipLoad: true, debugSpxEnabled: false, debugPendingCount: 0)));
    await tester.pump();
    expect(find.byKey(const ValueKey('check-tien-entry')), findsOneWidget);
    expect(find.text('Check tiền công ty'), findsWidgets);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('💰 Check tiền công ty'), findsOneWidget);
  });
}
