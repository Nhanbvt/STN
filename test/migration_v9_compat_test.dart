import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/db.dart';

/// Bản 1.3.3 đã ở schema v9 (có pending_trips + notified_trip_codes).
/// Bản sửa xoá-rồi-báo-lại không nâng số version; mở lại file v9 phải giữ nguyên dữ liệu.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('mở DB v9 của bản 1.3.3: giữ chuyến, chờ, mã đã báo, cài đặt; xoá chuyến gỡ mã', () async {
    final dir = Directory.systemTemp.createTempSync('stn_v9compat_');
    await databaseFactory.setDatabasesPath(dir.path);
    final path = p.join(dir.path, 'so_thu_nhap.db');
    final old = await openDatabase(path, version: 9, onCreate: (d, v) async {
      await d.execute('CREATE TABLE hubs(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, lat REAL, lng REAL, note TEXT, region TEXT)');
      await d.execute('CREATE TABLE phones(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, note TEXT, contacts TEXT)');
      await d.execute('CREATE TABLE trips(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, route TEXT, from_pts TEXT, to_pts TEXT, band_id INTEGER, price INTEGER, note TEXT, vehicle TEXT)');
      await d.execute('CREATE TABLE bands(id INTEGER PRIMARY KEY AUTOINCREMENT, vehicle TEXT, route TEXT, label TEXT, base_price INTEGER, placeholder INTEGER)');
      await d.execute('CREATE TABLE fuel(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, liters REAL, km REAL)');
      await d.execute('CREATE TABLE places(name TEXT PRIMARY KEY, uses INTEGER)');
      await d.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)');
      await d.execute('CREATE TABLE holiday_overrides(date TEXT PRIMARY KEY, is_holiday INTEGER)');
      await d.execute('CREATE TABLE pending_trips(id INTEGER PRIMARY KEY AUTOINCREMENT, code TEXT NOT NULL, date TEXT, dep_time TEXT, dep_place TEXT, arr_time TEXT, arr_place TEXT, stations TEXT, stops TEXT, raw_text TEXT, captured_at TEXT, status TEXT NOT NULL DEFAULT \'pending\')');
      await d.execute('CREATE TABLE notified_trip_codes(code TEXT PRIMARY KEY, notified_at TEXT)');
    });
    await old.insert('trips', {'date': '2026-11-24', 'route': 'Nội Vùng', 'from_pts': 'A', 'to_pts': 'B', 'price': 450000, 'note': 'LT0KEEP0000001 · 10:00–12:00', 'vehicle': vehicles[0]});
    await old.insert('trips', {'date': '2026-11-30', 'route': 'Nội Thành', 'from_pts': 'C', 'to_pts': 'D', 'price': 71680, 'note': 'LT1DEL00000001 · 20:00–21:00', 'vehicle': vehicles[0]});
    await old.insert('settings', {'k': 'name', 'v': 'Tài xế'});
    await old.insert('settings', {'k': 'driver_id', 'v': '12345'});
    await old.insert('holiday_overrides', {'date': '2026-11-24', 'is_holiday': 1});
    await old.insert('fuel', {'date': '2026-11-20', 'liters': 20.5, 'km': 180.0});
    await old.insert('pending_trips', {'code': 'LT1DEL00000001', 'date': '2026-11-30', 'dep_time': '20:00', 'dep_place': 'C', 'arr_time': '21:00', 'arr_place': 'D', 'stations': '2 Trạm', 'stops': '[]', 'raw_text': '', 'captured_at': '2026-11-30T10:00:00', 'status': 'saved'});
    await old.insert('pending_trips', {'code': 'LT1SKIP0000001', 'date': '2026-11-29', 'dep_time': '08:00', 'dep_place': 'E', 'arr_time': '09:00', 'arr_place': 'F', 'stations': '2 Trạm', 'stops': '[]', 'raw_text': '', 'captured_at': '', 'status': 'skipped'});
    await old.insert('notified_trip_codes', {'code': 'LT0KEEP0000001', 'notified_at': '2026-11-24T12:00:00'});
    await old.insert('notified_trip_codes', {'code': 'LT1DEL00000001', 'notified_at': '2026-11-30T10:00:00'});
    await old.insert('notified_trip_codes', {'code': 'LT1SKIP0000001', 'notified_at': '2026-11-29T08:00:00'});
    await old.close();

    await DB.init();
    expect(await DB.db.getVersion(), 11);
    expect(await DB.get('name'), 'Tài xế');
    expect(await DB.get('driver_id'), '12345');
    expect(await DB.holidayOverrides(), {'2026-11-24': true});
    final fuels = await DB.fuels();
    expect(fuels, hasLength(1));
    expect(fuels.single.liters, 20.5);
    final ts = await DB.trips();
    expect(ts.map((e) => e.note).toSet(), {
      'LT0KEEP0000001 · 10:00–12:00',
      'LT1DEL00000001 · 20:00–21:00',
    });
    expect(ts.where((e) => e.note.startsWith('LT0KEEP')).single.price, 450000);
    expect((await DB.pendingByCode('LT1DEL00000001'))!.status, 'saved');
    expect((await DB.pendingByCode('LT1SKIP0000001'))!.status, 'skipped');
    expect(await DB.isCodeNotified('LT0KEEP0000001'), isTrue);
    expect(await DB.isCodeNotified('LT1DEL00000001'), isTrue);
    expect(await DB.codesToNotify(['LT0KEEP0000001', 'LT1DEL00000001', 'LT1SKIP0000001']), isEmpty);

    final del = ts.firstWhere((e) => e.note.startsWith('LT1DEL'));
    expect(await DB.deleteTrip(del.id!), 'LT1DEL00000001');
    expect(await DB.trips(), hasLength(1));
    expect((await DB.trips()).single.note, startsWith('LT0KEEP'));
    expect(await DB.get('name'), 'Tài xế');
    expect(await DB.pendingByCode('LT1DEL00000001'), isNull);
    expect(await DB.isCodeNotified('LT1DEL00000001'), isFalse);
    expect(await DB.codesToNotify(['LT1DEL00000001']), ['LT1DEL00000001']);
    // Mã khác và lệnh bỏ qua không bị đụng.
    expect(await DB.isCodeNotified('LT0KEEP0000001'), isTrue);
    expect((await DB.pendingByCode('LT1SKIP0000001'))!.status, 'skipped');
    expect(await DB.codesToNotify(['LT1SKIP0000001']), isEmpty);
    expect(await DB.fuels(), hasLength(1));

    await DB.db.close();
    dir.deleteSync(recursive: true);
  });
}
