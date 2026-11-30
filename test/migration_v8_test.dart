import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/spx_parser.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('nâng DB v7 → v8: giữ chuyến/cài đặt, thêm bảng chuyến chờ', () async {
    final dir = Directory.systemTemp.createTempSync('stn_v8_');
    await databaseFactory.setDatabasesPath(dir.path);
    final path = p.join(dir.path, 'so_thu_nhap.db');
    final old = await openDatabase(path, version: 7, onCreate: (d, v) async {
      await d.execute('CREATE TABLE hubs(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, lat REAL, lng REAL, note TEXT, region TEXT)');
      await d.execute('CREATE TABLE phones(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, note TEXT, contacts TEXT)');
      await d.execute('CREATE TABLE trips(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, route TEXT, from_pts TEXT, to_pts TEXT, band_id INTEGER, price INTEGER, note TEXT, vehicle TEXT)');
      await d.execute('CREATE TABLE bands(id INTEGER PRIMARY KEY AUTOINCREMENT, vehicle TEXT, route TEXT, label TEXT, base_price INTEGER, placeholder INTEGER)');
      await d.execute('CREATE TABLE fuel(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, liters REAL, km REAL)');
      await d.execute('CREATE TABLE places(name TEXT PRIMARY KEY, uses INTEGER)');
      await d.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)');
      await d.execute('CREATE TABLE holiday_overrides(date TEXT PRIMARY KEY, is_holiday INTEGER)');
    });
    await old.insert('trips', {'date': '2026-11-24', 'route': 'Nội Vùng', 'from_pts': 'A', 'to_pts': 'B', 'price': 450000, 'note': 'LT0OLDCODE000', 'vehicle': vehicles[0]});
    await old.insert('settings', {'k': 'name', 'v': 'Tài xế'});
    await old.insert('holiday_overrides', {'date': '2026-11-24', 'is_holiday': 0});
    await old.close();

    await DB.init();
    expect(await DB.db.getVersion(), 11);
    final ts = await DB.trips();
    expect(ts.length, 1);
    expect(ts.first.price, 450000);
    expect(ts.first.note, 'LT0OLDCODE000');
    expect(await DB.get('name'), 'Tài xế');
    expect(await DB.holidayOverrides(), {'2026-11-24': false});

    expect(await DB.pendingCount(), 0);
    final parsed = parseSpxScreen('''
Line Haul
Chuyến xe
2026-11-29
LT0QBT545OZZ2
10:00
BD B Mega SOC
12:20
51-HCM D12/Nguyen Van Qua Hub
2 Trạm
''', now: DateTime(2026, 11, 30)).first;
    expect(await DB.addPendingTrip(parsed), isTrue);
    expect(await DB.pendingCount(), 1);
    expect(await DB.addPendingTrip(parsed), isFalse); // trùng chờ
    expect(await DB.codeExists('LT0OLDCODE000'), isTrue);

    final backup = await DB.exportAll();
    expect(backup['pending_trips'], isA<List>());
    expect((backup['pending_trips'] as List).length, 1);
    await DB.db.close();
    dir.deleteSync(recursive: true);
  });
}
