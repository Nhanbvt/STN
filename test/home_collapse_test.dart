import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/main.dart';
import 'package:so_thu_nhap/text_fold.dart';

// Dữ liệu giả, không phải chuyến thật.
List<Trip> fakeTrips() => [
      for (var i = 1; i <= 25; i++)
        Trip(
          id: i,
          date: '2026-11-${i.toString().padLeft(2, '0')}',
          route: 'Nội Thành',
          from: [i == 7 ? 'Bình Dương Mega SOC' : 'Kho A$i'],
          to: [i == 7 ? 'Quận 12 Hub' : 'Kho B$i'],
          price: 100000,
          note: 'LT0FAKECODE${i.toString().padLeft(3, '0')}',
          vehicle: vehicles[0],
        ),
    ];

void main() {
  late Directory dir;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('stn_collapse_');
    await databaseFactory.setDatabasesPath(dir.path);
    await DB.init();
    hideMoney.value = false;
  });
  tearDown(() async {
    hideMoney.value = false;
    await DB.db.close();
    dir.deleteSync(recursive: true);
  });

  test('tìm bỏ dấu, không phân biệt hoa thường', () {
    expect(foldVi('Bình Dương ĐÔNG'), 'binh duong dong');
    expect(foldContains('LT0ABC · Bình Dương Mega SOC → Quận 12', 'binh duong'), isTrue);
    expect(foldContains('Quận 12 Hub', 'QUAN 12'), isTrue);
    expect(foldContains('Kho A', 'lt0'), isFalse);
    expect(foldContains('bất kỳ', '  '), isTrue);
  });

  testWidgets('vuốt lên thu khung cam thành thanh mỏng; bấm thanh mở lại; tìm trên thanh; mắt ẩn tiền', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(home: Home(debugSkipLoad: true, debugSpxEnabled: false, debugPendingCount: 0, debugMonth: DateTime(2026, 11), debugTrips: fakeTrips())));
    await t.pump();

    final bar = find.byKey(const ValueKey('home-thin-bar'));
    double opacity() => t.widget<AnimatedOpacity>(find.ancestor(of: bar, matching: find.byType(AnimatedOpacity))).opacity;
    expect(opacity(), 0, reason: 'đầu danh sách: khung cam đầy đủ');
    expect(find.text('TỔNG CỘNG'), findsOneWidget);

    await t.drag(find.byKey(const ValueKey('home-scroll')), const Offset(0, -700));
    await t.pumpAndSettle();
    expect(opacity(), 1, reason: 'vuốt lên: hiện thanh mỏng');
    expect(find.text('Sổ Thu Nhập · Tháng 11/2026'), findsOneWidget);
    expect((t.widget(find.byKey(const ValueKey('home-thin-total'))) as Text).data, contains('đ'));

    // Mắt ẩn tiền áp dụng cho thanh mỏng.
    hideMoney.value = true;
    await t.pump();
    expect((t.widget(find.byKey(const ValueKey('home-thin-total'))) as Text).data, '********');
    hideMoney.value = false;
    await t.pump();

    // Tìm trên thanh mỏng: bỏ dấu, lọc ngay.
    await t.tap(find.byKey(const ValueKey('home-thin-search')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('home-thin-search-field')), 'binh duong');
    await t.pumpAndSettle();
    expect(find.textContaining('LT0FAKECODE007'), findsOneWidget);
    expect(find.textContaining('LT0FAKECODE008'), findsNothing);
    expect(opacity(), 1, reason: 'đang tìm thì thanh mỏng không bật mở lại');
    await t.tap(find.byKey(const ValueKey('home-thin-search-clear')));
    await t.pumpAndSettle();
    expect((t.widget(find.byKey(const ValueKey('home-thin-search-field'))) as TextField).controller!.text, '');

    // Bấm thanh mỏng: cuộn về đầu, khung cam mở lại.
    await t.tap(find.byKey(const ValueKey('home-thin-bar-tap')));
    await t.pumpAndSettle();
    expect(opacity(), 0);
    expect(find.text('TỔNG CỘNG'), findsOneWidget);
  });
}
