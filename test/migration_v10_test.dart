import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/check_tien_models.dart';
import 'package:so_thu_nhap/db.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('nâng DB v9 → v10: giữ chuyến, thêm bảng check_tien_snapshots', () async {
    final dir = Directory.systemTemp.createTempSync('stn_v10_');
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
      await d.execute("CREATE TABLE pending_trips(id INTEGER PRIMARY KEY AUTOINCREMENT, code TEXT NOT NULL, date TEXT, dep_time TEXT, dep_place TEXT, arr_time TEXT, arr_place TEXT, stations TEXT, stops TEXT, raw_text TEXT, captured_at TEXT, status TEXT NOT NULL DEFAULT 'pending')");
      await d.execute('CREATE TABLE notified_trip_codes(code TEXT PRIMARY KEY, notified_at TEXT)');
    });
    await old.insert('trips', {'date': '2026-11-24', 'route': 'Nội Vùng', 'from_pts': 'A', 'to_pts': 'B', 'price': 450000, 'note': 'LT0KEEP0000001 · 10:00–12:00', 'vehicle': vehicles[0]});
    await old.insert('settings', {'k': 'name', 'v': 'Tài xế'});
    await old.close();

    await DB.init();
    expect(await DB.db.getVersion(), 11);
    expect((await DB.trips()).single.price, 450000);
    expect(await DB.get('name'), 'Tài xế');
    final names = (await DB.db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'")).map((e) => '${e['name']}').toSet();
    expect(names, contains('check_tien_snapshots'));
    expect(names, contains('notified_trip_codes'));

    await DB.saveCheckTienSnapshot(CheckTienSnapshot(
      month: '2026-11',
      email: 'a@b.c',
      checkedAt: '2026-11-30T17:00:00',
      trips: const [CompanyTrip(code: 'LT9DMS7UZ5B7H', date: '2026-11-01', fee: 198400)],
      totals: const CompanyTotals(phiDichVu: 198400, tongCong: 198400),
      matchPct: 100,
      khop: 1,
      lech: 0,
      thieu: 0,
      chuaCo: 0,
    ));
    final snap = await DB.latestCheckTienSnapshot(month: '2026-11');
    expect(snap, isNotNull);
    expect(snap!.trips.single.code, 'LT9DMS7UZ5B7H');
    expect((await DB.trips()).single.note, startsWith('LT0KEEP'));

    await DB.db.close();
    dir.deleteSync(recursive: true);
  });
}
