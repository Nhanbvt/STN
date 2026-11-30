import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/spx_capture.dart';

const listA = '''
Line Haul
Chuyến xe
2026-11-30
LT1QBM546NEW01
20:00
21:00
51-HCM Go Vap/Pham Van Chi Hub
HCM Mega SOC
2 Trạm
''';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory dir;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('stn_notify_');
    await databaseFactory.setDatabasesPath(dir.path);
    await DB.init();
  });
  tearDown(() async {
    await DB.db.close();
    dir.deleteSync(recursive: true);
  });

  test('chỉ báo mã chưa từng thấy; đã chờ, đã bỏ qua, đã có trong sổ, đã báo thì thôi', () async {
    expect(await DB.codesToNotify(['LT1QBM546NEW01']), ['LT1QBM546NEW01']);

    expect(await ingestSpxText(listA), 1);
    expect(await DB.codesToNotify(['LT1QBM546NEW01']), isEmpty, reason: 'đã vào bảng chờ');

    final p = (await DB.pendingTrips()).single;
    await DB.skipPending(p.id!);
    expect(await DB.codesToNotify(['LT1QBM546NEW01']), isEmpty, reason: 'đã bỏ qua vẫn tính là đã xem');

    await DB.saveTrip(Trip(
      date: '2026-11-30',
      route: 'Nội Thành',
      vehicle: vehicles[0],
      from: ['A'],
      to: ['B'],
      note: 'LT1SAVED000001 · 10:00–12:00',
    ));
    expect(await DB.codesToNotify(['LT1SAVED000001']), isEmpty, reason: 'đã có trong sổ');

    await DB.markCodesNotified(['LT1ONLYNOTIF01']);
    expect(await DB.codesToNotify(['LT1ONLYNOTIF01', 'LT1FRESH000001']), ['LT1FRESH000001']);
    expect(await DB.isCodeNotified('LT1ONLYNOTIF01'), isTrue);

    // ingest lần hai cùng mã không thêm, không làm mã mới
    expect(await ingestSpxText(listA), 0);
    expect(await DB.codesToNotify(['LT1QBM546NEW01']), isEmpty);
  });

  test('mã trùng trong cùng lần quét chỉ báo một lần', () async {
    final a = await DB.codesToNotify(['LT1DUP00000001', 'lt1dup00000001', 'LT1DUP00000001']);
    expect(a, ['LT1DUP00000001']);
  });
}
