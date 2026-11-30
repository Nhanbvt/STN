import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/main.dart';
import 'package:so_thu_nhap/spx_settings.dart';

void main() {
  late Directory dir;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('stn_entry_');
    await databaseFactory.setDatabasesPath(dir.path);
    await DB.init();
  });
  tearDown(() async {
    await DB.db.close();
    dir.deleteSync(recursive: true);
  });

  testWidgets('dải trang chủ hiện Chuyến chờ (N) khi có chuyến chờ', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(
      home: Home(debugSkipLoad: true, debugSpxEnabled: true, debugPendingCount: 2, debugName: 'Tài xế', debugVehicle: 'Xe Van < 1 Tấn'),
    ));
    await tester.pump();

    expect(find.byKey(const ValueKey('spx-pending-entry')), findsOneWidget);
    expect(find.text('Chuyến chờ (2)'), findsOneWidget);
  });

  testWidgets('dải trang chủ vẫn hiện khi N=0 nếu đã bật SPX', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(
      home: Home(debugSkipLoad: true, debugSpxEnabled: true, debugPendingCount: 0),
    ));
    await tester.pump();
    expect(find.byKey(const ValueKey('spx-pending-entry')), findsOneWidget);
    expect(find.text('Chuyến chờ (0)'), findsOneWidget);
  });

  testWidgets('ẩn dải khi tắt SPX và không có chuyến chờ', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(
      home: Home(debugSkipLoad: true, debugSpxEnabled: false, debugPendingCount: 0),
    ));
    await tester.pump();
    expect(find.byKey(const ValueKey('spx-pending-entry')), findsNothing);
  });

  testWidgets('menu có mục Chuyến chờ xác nhận', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(
      home: Home(debugSkipLoad: true, debugSpxEnabled: true, debugPendingCount: 3),
    ));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('📋 Chuyến chờ xác nhận (3)'), findsOneWidget);
  });

  testWidgets('màn cài đặt SPX luôn có nút Chuyến chờ', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(
      home: SpxSettingsPage(debugEnabled: true, debugPending: 0),
    ));
    await tester.pump();
    expect(find.byKey(const ValueKey('spx-pending-entry')), findsOneWidget);
    expect(find.text('Chuyến chờ (0)'), findsOneWidget);
  });
}
