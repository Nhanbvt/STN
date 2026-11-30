import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/spx_capture.dart';
import 'package:so_thu_nhap/spx_parser.dart';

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


  test('xoá chuyến khỏi sổ thì gỡ mã đã báo và hàng chờ, lần quét sau thêm lại và được báo', () async {
    expect(await ingestSpxText(listA), 1);
    var p = (await DB.pendingTrips()).single;
    expect(p.code, 'LT1QBM546NEW01');
    await DB.saveTrip(Trip(
      date: '2026-11-30',
      route: 'Nội Thành',
      vehicle: vehicles[0],
      from: ['51-HCM Go Vap/Pham Van Chi Hub'],
      to: ['HCM Mega SOC'],
      note: formatSpxNote(p.code, p.stops, stations: p.stations),
    ));
    await DB.markPendingSaved(p.id!);
    expect(await DB.pendingCount(), 0);
    expect(await DB.codeExists('LT1QBM546NEW01'), isTrue);
    expect(await DB.isCodeKnown('LT1QBM546NEW01'), isTrue);
    expect(await ingestSpxText(listA), 0);

    final trip = (await DB.trips()).single;
    final forgotten = await DB.deleteTrip(trip.id!);
    expect(forgotten, 'LT1QBM546NEW01');
    expect(await DB.codeExists('LT1QBM546NEW01'), isFalse);
    expect(await DB.isCodeNotified('LT1QBM546NEW01'), isFalse);
    expect(await DB.pendingByCode('LT1QBM546NEW01'), isNull);
    expect(await DB.isCodeKnown('LT1QBM546NEW01'), isFalse);
    expect(await DB.codesToNotify(['LT1QBM546NEW01']), ['LT1QBM546NEW01']);

    expect(await ingestSpxText(listA), 1);
    p = (await DB.pendingTrips()).single;
    expect(p.code, 'LT1QBM546NEW01');
    expect(p.status, 'pending');
    expect(await DB.codesToNotify(['LT1QBM546NEW01']), isEmpty);
  });

  test('bỏ qua vẫn bị chặn; chỉ khi xoá khỏi sổ mới mở lại', () async {
    expect(await ingestSpxText(listA), 1);
    final p = (await DB.pendingTrips()).single;
    await DB.skipPending(p.id!);
    expect(await DB.pendingCount(), 0);
    expect(await ingestSpxText(listA), 0, reason: 'đã bỏ qua thì không thêm lại');
    expect(await DB.codesToNotify(['LT1QBM546NEW01']), isEmpty);

    // Chưa có trong sổ: quên mã không xảy ra khi không xoá chuyến sổ.
    expect(await DB.pendingByCode('LT1QBM546NEW01'), isNotNull);

    // Giả sử anh lưu vào sổ rồi xoá: mở lại cả lệnh bỏ qua cũ.
    await DB.saveTrip(Trip(
      date: '2026-11-30',
      route: 'Nội Thành',
      vehicle: vehicles[0],
      from: ['A'],
      to: ['B'],
      note: 'LT1QBM546NEW01 · 20:00–21:00',
    ));
    final trip = (await DB.trips()).single;
    expect(await DB.deleteTrip(trip.id!), 'LT1QBM546NEW01');
    expect(await DB.pendingByCode('LT1QBM546NEW01'), isNull);
    expect(await DB.codesToNotify(['LT1QBM546NEW01']), ['LT1QBM546NEW01']);
    expect(await ingestSpxText(listA), 1);
  });

  test('xoá một chuyến không gỡ mã nếu sổ còn chuyến khác cùng mã', () async {
    await DB.saveTrip(Trip(date: '2026-11-30', route: 'Nội Thành', vehicle: vehicles[0], from: ['A'], to: ['B'], note: 'LT1SHARE000001 · 10:00–11:00'));
    await DB.saveTrip(Trip(date: '2026-11-29', route: 'Nội Thành', vehicle: vehicles[0], from: ['C'], to: ['D'], note: 'LT1SHARE000001 · 12:00–13:00'));
    await DB.markCodesNotified(['LT1SHARE000001']);
    final ts = await DB.trips();
    expect(ts, hasLength(2));
    expect(await DB.deleteTrip(ts.first.id!), isNull);
    expect(await DB.codeExists('LT1SHARE000001'), isTrue);
    expect(await DB.isCodeNotified('LT1SHARE000001'), isTrue);
    expect(await DB.codesToNotify(['LT1SHARE000001']), isEmpty);
  });
}
