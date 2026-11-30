import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/db.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('nâng DB v8 → v9: giữ chuyến/chờ, thêm bảng mã đã báo', () async {
    final dir = Directory.systemTemp.createTempSync('stn_v9_');
    await databaseFactory.setDatabasesPath(dir.path);
    final path = p.join(dir.path, 'so_thu_nhap.db');
    final old = await openDatabase(path, version: 8, onCreate: (d, v) async {
      await d.execute('CREATE TABLE hubs(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, lat REAL, lng REAL, note TEXT, region TEXT)');
      await d.execute('CREATE TABLE phones(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, note TEXT, contacts TEXT)');
      await d.execute('CREATE TABLE trips(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, route TEXT, from_pts TEXT, to_pts TEXT, band_id INTEGER, price INTEGER, note TEXT, vehicle TEXT)');
      await d.execute('CREATE TABLE bands(id INTEGER PRIMARY KEY AUTOINCREMENT, vehicle TEXT, route TEXT, label TEXT, base_price INTEGER, placeholder INTEGER)');
      await d.execute('CREATE TABLE fuel(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, liters REAL, km REAL)');
      await d.execute('CREATE TABLE places(name TEXT PRIMARY KEY, uses INTEGER)');
      await d.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)');
      await d.execute('CREATE TABLE holiday_overrides(date TEXT PRIMARY KEY, is_holiday INTEGER)');
      await d.execute('CREATE TABLE pending_trips(id INTEGER PRIMARY KEY AUTOINCREMENT, code TEXT NOT NULL, date TEXT, dep_time TEXT, dep_place TEXT, arr_time TEXT, arr_place TEXT, stations TEXT, stops TEXT, raw_text TEXT, captured_at TEXT, status TEXT NOT NULL DEFAULT \'pending\')');
    });
    await old.insert('trips', {'date': '2026-11-24', 'route': 'Nội Vùng', 'from_pts': 'A', 'to_pts': 'B', 'price': 450000, 'note': 'LT0OLDCODE000 · 10:00–12:00', 'vehicle': vehicles[0]});
    await old.insert('settings', {'k': 'name', 'v': 'Tài xế'});
    await old.insert('pending_trips', {'code': 'LT1PENDING0001', 'date': '2026-11-30', 'dep_time': '20:00', 'dep_place': 'A', 'arr_time': '21:00', 'arr_place': 'B', 'stations': '2 Trạm', 'stops': '[]', 'raw_text': '', 'captured_at': '', 'status': 'skipped'});
    await old.close();

    await DB.init();
    expect(await DB.db.getVersion(), 11);
    final ts = await DB.trips();
    expect(ts, hasLength(1));
    expect(ts.first.price, 450000);
    expect(await DB.get('name'), 'Tài xế');
    expect(await DB.pendingByCode('LT1PENDING0001'), isNotNull);

    final names = (await DB.db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'")).map((e) => '${e['name']}').toSet();
    expect(names, contains('notified_trip_codes'));
    expect(await DB.isCodeKnown('LT0OLDCODE000'), isTrue);
    expect(await DB.isCodeKnown('LT1PENDING0001'), isTrue);
    expect(await DB.codesToNotify(['LT0OLDCODE000', 'LT1PENDING0001', 'LT1BRANDNEW001']), ['LT1BRANDNEW001']);

    await DB.db.close();
    dir.deleteSync(recursive: true);
  });
}
