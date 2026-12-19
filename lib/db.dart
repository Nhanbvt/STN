import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'contacts.dart';
import 'hub_seed.dart';
import 'hub_seed_vung.dart';
import 'hub_region.dart';
import 'price_table.dart';
import 'spx_parser.dart';
import 'check_tien_models.dart';
import 'doi_chieu.dart';
export 'payroll.dart';

const vehicles = ['Xe Van < 1 Tấn', 'Xe Tải 2 Tấn', 'Xe Tải 5 Tấn', 'Xe Tải 8 Tấn'];
const routeTypes = ['Nội Thành', 'Nội Vùng', 'Liên Vùng'];
const noiThanhMultiplier = 1.28;
const luongThang = 5310000;
const dinhMuc = 12.5; // L/100km

class Band {
  int? id;
  String vehicle, route, label;
  int basePrice;
  bool placeholder;
  Band({this.id, required this.vehicle, required this.route, required this.label, required this.basePrice, this.placeholder = false});
  int get price => route == 'Nội Thành' ? (basePrice * noiThanhMultiplier).round() : basePrice;
  Map<String, Object?> toMap() => {'id': id, 'vehicle': vehicle, 'route': route, 'label': label, 'base_price': basePrice, 'placeholder': placeholder ? 1 : 0};
  static Band from(Map m) => Band(id: m['id'] as int?, vehicle: '${m['vehicle']}', route: '${m['route']}', label: '${m['label']}', basePrice: (m['base_price'] as num).toInt(), placeholder: (m['placeholder'] ?? 0) == 1);
}

class Trip {
  int? id;
  String date, route, note, vehicle;
  List<String> from, to;
  int? bandId;
  int price;
  Trip({this.id, required this.date, required this.route, required this.from, required this.to, this.bandId, this.price = 0, this.note = '', required this.vehicle});
  String get fromText => from.where((e) => e.trim().isNotEmpty).join(' + ');
  String get toText => to.where((e) => e.trim().isNotEmpty).join(' + ');
  Map<String, Object?> toMap() => {'id': id, 'date': date, 'route': route, 'from_pts': from.join('\n'), 'to_pts': to.join('\n'), 'band_id': bandId, 'price': price, 'note': note, 'vehicle': vehicle};
  static Trip from_(Map m) => Trip(id: m['id'] as int?, date: '${m['date']}', route: '${m['route']}', from: '${m['from_pts']}'.split('\n'), to: '${m['to_pts']}'.split('\n'), bandId: m['band_id'] as int?, price: (m['price'] as num? ?? 0).toInt(), note: '${m['note'] ?? ''}', vehicle: '${m['vehicle'] ?? vehicles[0]}');
}

class Fuel {
  int? id;
  String date;
  double liters, km;
  Fuel({this.id, required this.date, required this.liters, required this.km});
  double get allowed => km * dinhMuc / 100;
  double get delta => allowed - liters;
  Map<String, Object?> toMap() => {'id': id, 'date': date, 'liters': liters, 'km': km};
  static Fuel from(Map m) => Fuel(id: m['id'] as int?, date: '${m['date']}', liters: (m['liters'] as num).toDouble(), km: (m['km'] as num).toDouble());
}

class DB {
  static late Database db;
  static Future<void> init() async {
    // QUY TẮC: migration chỉ được THÊM (bảng/cột mới), không xoá dữ liệu người dùng.
    db = await openDatabase(p.join(await getDatabasesPath(), 'so_thu_nhap.db'), version: 12, onUpgrade: (d, o, n) async {
      if (o < 2) await seedPrices(d, migrate: true);
      if (o < 3) { await d.execute(_hubSql); await dedupe(d); }
      if (o < 4) await d.execute(_phoneSql);
      if (o < 5) {
        final cols = (await d.rawQuery('PRAGMA table_info(phones)')).map((e) => '${e['name']}').toSet();
        if (!cols.contains('contacts')) await d.execute('ALTER TABLE phones ADD COLUMN contacts TEXT');
        // Chuyển SĐT cũ thành liên hệ đầu tiên (giữ nguyên cột phone/note cũ).
        for (final r in await d.query('phones')) {
          if ('${r['contacts'] ?? ''}'.isNotEmpty || '${r['phone'] ?? ''}'.trim().isEmpty) continue;
          await d.update('phones', {'contacts': encodeContacts(contactsOf(r))}, where: 'id=?', whereArgs: [r['id']]);
        }
      }
      if (o < 6) {
        final cols = (await d.rawQuery('PRAGMA table_info(hubs)')).map((e) => '${e['name']}').toSet();
        if (!cols.contains('region')) await d.execute('ALTER TABLE hubs ADD COLUMN region TEXT');
        // Phân loại lại: LAN/TGG/BTE → nội vùng; Seller → seller; còn lại theo quy tắc (giữ nguyên SĐT/định vị).
        for (final r in await d.query('hubs')) {
          await d.update('hubs', {'region': classifyHubRegion('${r['name']}')}, where: 'id=?', whereArgs: [r['id']]);
        }
      }
      if (o < 7) await d.execute(_holidaySql); // ngày lễ chỉnh tay (bảng mới, không đụng dữ liệu cũ)
      if (o < 8) await d.execute(_pendingSql); // chuyến chờ xác nhận từ SPX (bảng mới)
      if (o < 9) { await d.execute(_notifiedSql); await seedNotifiedFromExisting(d); } // mã đã báo, không báo lại
      if (o < 10) await d.execute(_checkTienSql); // bản lưu check tiền công ty (chỉ thêm)
      if (o < 11) { await d.execute(_spxScanSql); await d.execute(_dateFixSql); } // đối chiếu SPX (bảng mới, chỉ thêm)
      if (o < 12) await d.execute(_syncLogSql); // đồng bộ theo app tài xế, lưu dữ liệu cũ để Hoàn tác (bảng mới)
    }, onCreate: (d, v) async {
      await d.execute(_hubSql);
      await d.execute(_phoneSql);
      await d.execute(_holidaySql);
      await d.execute(_pendingSql);
      await d.execute(_notifiedSql);
      await d.execute(_checkTienSql);
      await d.execute(_spxScanSql);
      await d.execute(_dateFixSql);
      await d.execute(_syncLogSql);
      await d.execute('CREATE TABLE trips(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, route TEXT, from_pts TEXT, to_pts TEXT, band_id INTEGER, price INTEGER, note TEXT, vehicle TEXT)');
      await d.execute('CREATE TABLE bands(id INTEGER PRIMARY KEY AUTOINCREMENT, vehicle TEXT, route TEXT, label TEXT, base_price INTEGER, placeholder INTEGER)');
      await d.execute('CREATE TABLE fuel(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, liters REAL, km REAL)');
      await d.execute('CREATE TABLE places(name TEXT PRIMARY KEY, uses INTEGER)');
      await d.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)');
      await seedPrices(d);
      for (final e in {'gia_ghep_di': '30000', 'gia_ghep_den': '30000', 'name': 'Bùi Văn Trung Nhân', 'driver_id': '', 'vehicle': vehicles[0]}.entries) {
        await d.insert('settings', {'k': e.key, 'v': e.value});
      }
    });
    if (_needRecompute) await recomputeAll();
  }

  /// Nạp bảng giá đầy đủ; khi migrate thì gán lại band cho chuyến cũ theo nhãn km rồi tính lại giá.
  static Future<void> seedPrices(Database d, {bool migrate = false}) async {
    final old = {for (final r in await d.query('bands')) r['id']: r};
    await d.delete('bands');
    final ids = <String, int>{};
    for (final (v, r, l, pr) in priceTable) {
      ids['$v|$r|$l'] = await d.insert('bands', {'vehicle': v, 'route': r, 'label': l, 'base_price': pr, 'placeholder': 0});
    }
    if (!migrate) return;
    for (final t in await d.query('trips')) {
      final ob = old[t['band_id']];
      final lbl = ob == null ? '' : '${ob['label']}'.split(' ').first;
      final key = ids.keys.firstWhere((k) => k.startsWith('${t['vehicle']}|${t['route']}|$lbl '), orElse: () => ids.keys.firstWhere((k) => k.startsWith('${t['vehicle']}|${t['route']}|'), orElse: () => ''));
      await d.update('trips', {'band_id': ids[key]}, where: 'id=?', whereArgs: [t['id']]);
    }
    _needRecompute = true;
  }
  static bool _needRecompute = false;
  /// Ngày lễ chỉnh tay: is_holiday 1 = thêm, 0 = bỏ ngày lễ có sẵn.
  static const _holidaySql = 'CREATE TABLE IF NOT EXISTS holiday_overrides(date TEXT PRIMARY KEY, is_holiday INTEGER)';
  static const _pendingSql = 'CREATE TABLE IF NOT EXISTS pending_trips(id INTEGER PRIMARY KEY AUTOINCREMENT, code TEXT NOT NULL, date TEXT, dep_time TEXT, dep_place TEXT, arr_time TEXT, arr_place TEXT, stations TEXT, stops TEXT, raw_text TEXT, captured_at TEXT, status TEXT NOT NULL DEFAULT \'pending\')';
  static const _notifiedSql = 'CREATE TABLE IF NOT EXISTS notified_trip_codes(code TEXT PRIMARY KEY, notified_at TEXT)';
  static const _checkTienSql = 'CREATE TABLE IF NOT EXISTS check_tien_snapshots(id INTEGER PRIMARY KEY AUTOINCREMENT, month TEXT NOT NULL, email TEXT NOT NULL, checked_at TEXT NOT NULL, trips_json TEXT NOT NULL, totals_json TEXT NOT NULL, match_pct REAL, khop INTEGER, lech INTEGER, thieu INTEGER, chua_co INTEGER, so_trip_money INTEGER, cty_phi_dv REAL, cty_tong REAL, so_tong INTEGER)';
  static const _exportTables = ['trips', 'bands', 'fuel', 'places', 'settings', 'hubs', 'phones', 'holiday_overrides', 'pending_trips', 'notified_trip_codes', 'check_tien_snapshots'];

  static Future<int> saveCheckTienSnapshot(CheckTienSnapshot s) async =>
      db.insert('check_tien_snapshots', s.toRow()..remove('id'));

  static Future<CheckTienSnapshot?> latestCheckTienSnapshot({String? month, String? email}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (month != null) { where.add('month=?'); args.add(month); }
    if (email != null) { where.add('email=?'); args.add(email); }
    final r = await db.query('check_tien_snapshots', where: where.isEmpty ? null : where.join(' AND '), whereArgs: args.isEmpty ? null : args, orderBy: 'checked_at DESC, id DESC', limit: 1);
    return r.isEmpty ? null : CheckTienSnapshot.fromRow(r.first);
  }

  static Future<List<CheckTienSnapshot>> checkTienHistory({String? month, String? email, int limit = 24}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (month != null) { where.add('month=?'); args.add(month); }
    if (email != null) { where.add('email=?'); args.add(email); }
    final r = await db.query('check_tien_snapshots', where: where.isEmpty ? null : where.join(' AND '), whereArgs: args.isEmpty ? null : args, orderBy: 'checked_at ASC, id ASC', limit: limit);
    return r.map(CheckTienSnapshot.fromRow).toList();
  }

  static Future<List<String>> checkTienMonthsWithSnapshot({String? email}) async {
    final r = await db.query('check_tien_snapshots', distinct: true, columns: ['month'], where: email == null ? null : 'email=?', whereArgs: email == null ? null : [email], orderBy: 'month DESC');
    return r.map((e) => '${e['month']}').toList();
  }


  /// Đánh dấu mã đã có trong sổ hoặc bảng chờ để không báo lại sau khi nâng bản.
  static Future<void> seedNotifiedFromExisting(DatabaseExecutor d) async {
    final now = DateTime.now().toIso8601String();
    Future<void> add(String raw) async {
      final c = (tripCodeOf(raw) ?? raw).trim().toUpperCase();
      if (c.isEmpty || !c.startsWith('LT')) return;
      await d.insert('notified_trip_codes', {'code': c, 'notified_at': now}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    try {
      for (final r in await d.query('trips', columns: ['note'])) {
        await add('${r['note'] ?? ''}');
      }
    } catch (_) {}
    try {
      for (final r in await d.query('pending_trips', columns: ['code'])) {
        await add('${r['code'] ?? ''}');
      }
    } catch (_) {}
  }

  static Future<Map<String, bool>> holidayOverrides() async => {for (final r in await db.query('holiday_overrides')) '${r['date']}': r['is_holiday'] == 1};
  /// [value] null = xoá ghi đè (về theo danh sách có sẵn).
  static Future<void> setHolidayOverride(String date, bool? value) async {
    if (value == null) {
      await db.delete('holiday_overrides', where: 'date=?', whereArgs: [date]);
    } else {
      await db.insert('holiday_overrides', {'date': date, 'is_holiday': value ? 1 : 0}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }
  static const _spxScanSql = 'CREATE TABLE IF NOT EXISTS spx_scans(code TEXT PRIMARY KEY, card_date TEXT, dep_time TEXT, arr_time TEXT, dep_place TEXT, arr_place TEXT, stops TEXT, done_date TEXT, done_time TEXT, seen_at TEXT)';
  static const _dateFixSql = 'CREATE TABLE IF NOT EXISTS trip_date_fixes(id INTEGER PRIMARY KEY AUTOINCREMENT, trip_id INTEGER NOT NULL, code TEXT, old_date TEXT NOT NULL, new_date TEXT NOT NULL, fixed_at TEXT, undone INTEGER NOT NULL DEFAULT 0)';

  static const _syncLogSql = 'CREATE TABLE IF NOT EXISTS trip_sync_log(id INTEGER PRIMARY KEY AUTOINCREMENT, batch TEXT NOT NULL, trip_id INTEGER NOT NULL, code TEXT, old_json TEXT NOT NULL, new_json TEXT NOT NULL, synced_at TEXT, undone INTEGER NOT NULL DEFAULT 0)';

  static Map<String, Object?> _syncSide(TripSync c, {required bool old}) => {
        'date': old ? c.oldDate : c.newDate,
        'note': old ? c.oldNote : c.newNote,
        'from': old ? c.oldFrom : c.newFrom,
        'to': old ? c.oldTo : c.newTo,
      };

  /// Lưu đồng bộ theo app tài xế: chỉ đổi date, note, from_pts, to_pts. KHÔNG đổi giá.
  /// Ghi dữ liệu cũ vào trip_sync_log trong cùng giao dịch. Trả về mã lô (để Hoàn tác tất cả).
  static Future<String?> applyTripSyncs(List<TripSync> changes) async {
    if (changes.isEmpty) return null;
    final batch = DateTime.now().microsecondsSinceEpoch.toString();
    final now = DateTime.now().toIso8601String();
    final codes = <String>[];
    await db.transaction((tx) async {
      for (final c in changes) {
        final r = await tx.query('trips', where: 'id=?', whereArgs: [c.tripId], limit: 1);
        if (r.isEmpty) continue;
        final cur = Trip.from_(r.first);
        // Chuyến đã đổi khác lúc đề xuất thì bỏ qua (không đè).
        if (cur.date != c.oldDate || cur.note != c.oldNote || cur.from.join('\n') != c.oldFrom.join('\n') || cur.to.join('\n') != c.oldTo.join('\n')) continue;
        // Không bao giờ tạo trùng mã: mã mới đã nằm ở chuyến khác thì bỏ qua.
        final nc = tripCodeOf(c.newNote);
        if (nc != null && nc != tripCodeOf(cur.note)) {
          final others = await tx.rawQuery('SELECT note FROM trips WHERE id != ?', [c.tripId]);
          if (others.any((o) => tripCodeOf('${o['note'] ?? ''}') == nc)) continue;
        }
        await tx.update('trips', {'date': c.newDate, 'note': c.newNote, 'from_pts': c.newFrom.join('\n'), 'to_pts': c.newTo.join('\n')}, where: 'id=?', whereArgs: [c.tripId]);
        await tx.insert('trip_sync_log', {
          'batch': batch,
          'trip_id': c.tripId,
          'code': c.code,
          'old_json': jsonEncode(_syncSide(c, old: true)),
          'new_json': jsonEncode(_syncSide(c, old: false)),
          'synced_at': now,
          'undone': 0,
        });
        codes.add(c.code);
      }
    });
    if (codes.isEmpty) return null;
    await markCodesNotified(codes);
    return batch;
  }

  static TripSyncLog _syncFrom(Map m) {
    final o = jsonDecode('${m['old_json']}') as Map;
    final n = jsonDecode('${m['new_json']}') as Map;
    List<String> l(Object? x) => x is List ? [for (final e in x) '$e'] : <String>[];
    return TripSyncLog(
      id: (m['id'] as num).toInt(),
      tripId: (m['trip_id'] as num).toInt(),
      batch: '${m['batch']}',
      code: '${m['code'] ?? ''}',
      syncedAt: '${m['synced_at'] ?? ''}',
      undone: (m['undone'] as num? ?? 0) != 0,
      change: TripSync(
        tripId: (m['trip_id'] as num).toInt(),
        code: '${m['code'] ?? ''}',
        oldDate: '${o['date']}',
        newDate: '${n['date']}',
        oldNote: '${o['note']}',
        newNote: '${n['note']}',
        oldFrom: l(o['from']),
        newFrom: l(n['from']),
        oldTo: l(o['to']),
        newTo: l(n['to']),
      ),
    );
  }

  static Future<List<TripSyncLog>> tripSyncLogs() async => (await db.query('trip_sync_log', orderBy: 'id DESC')).map(_syncFrom).toList();

  /// Hoàn tác một lần đồng bộ: chỉ trả lại khi chuyến vẫn đúng như lúc đồng bộ (không đè sửa tay sau đó).
  static Future<bool> undoTripSync(int id) async {
    return db.transaction((tx) async {
      final r = await tx.query('trip_sync_log', where: 'id=?', whereArgs: [id], limit: 1);
      if (r.isEmpty) return false;
      final log = _syncFrom(r.first);
      if (log.undone) return false;
      final c = log.change;
      final t = await tx.query('trips', where: 'id=?', whereArgs: [c.tripId], limit: 1);
      var ok = false;
      if (t.isNotEmpty) {
        final cur = Trip.from_(t.first);
        if (cur.date == c.newDate && cur.note == c.newNote && cur.from.join('\n') == c.newFrom.join('\n') && cur.to.join('\n') == c.newTo.join('\n')) {
          await tx.update('trips', {'date': c.oldDate, 'note': c.oldNote, 'from_pts': c.oldFrom.join('\n'), 'to_pts': c.oldTo.join('\n')}, where: 'id=?', whereArgs: [c.tripId]);
          ok = true;
        }
      }
      await tx.update('trip_sync_log', {'undone': 1}, where: 'id=?', whereArgs: [id]);
      return ok;
    });
  }

  static Future<int> undoTripSyncBatch(String batch) async {
    var n = 0;
    for (final l in (await tripSyncLogs()).where((e) => e.batch == batch && !e.undone)) {
      if (await undoTripSync(l.id)) n++;
    }
    return n;
  }

  // ---------------- Đối chiếu SPX ----------------
  static SpxScan _scanFrom(Map m) => SpxScan(
        code: '${m['code']}',
        cardDate: '${m['card_date'] ?? ''}',
        depTime: '${m['dep_time'] ?? ''}',
        arrTime: '${m['arr_time'] ?? ''}',
        depPlace: '${m['dep_place'] ?? ''}',
        arrPlace: '${m['arr_place'] ?? ''}',
        stops: PendingTrip.decodeStops('${m['stops'] ?? ''}'),
        doneDate: (m['done_date'] as String?)?.isEmpty == true ? null : m['done_date'] as String?,
        doneTime: (m['done_time'] as String?)?.isEmpty == true ? null : m['done_time'] as String?,
        seenAt: '${m['seen_at'] ?? ''}',
      );

  static Future<List<SpxScan>> spxScans() async => (await db.query('spx_scans')).map(_scanFrom).toList();

  static Future<SpxScan?> spxScan(String code) async {
    final r = await db.query('spx_scans', where: 'code=?', whereArgs: [code.trim().toUpperCase()], limit: 1);
    return r.isEmpty ? null : _scanFrom(r.first);
  }

  /// Lưu/cập nhật thẻ quét được. Giữ ngày "Đã giao hàng" đã có, giữ danh sách trạm đầy đủ hơn.
  /// [freshStops]: thẻ đọc lại từ ảnh iOS (đủ cả thẻ) thì lấy trạm mới, bỏ trạm cũ đọc lỗi.
  static Future<void> upsertSpxScan(SpxScan s, {bool freshStops = false}) async {
    final code = s.code.trim().toUpperCase();
    if (code.isEmpty) return;
    final old = await spxScan(code);
    var next = s;
    if (old != null) {
      final keepStops = !(freshStops && namedStopCount(s.stops) >= 2) && namedStopCount(old.stops) > namedStopCount(s.stops);
      next = SpxScan(
        code: code,
        cardDate: s.cardDate.isEmpty ? old.cardDate : s.cardDate,
        depTime: keepStops || s.depTime.isEmpty ? old.depTime : s.depTime,
        arrTime: keepStops || s.arrTime.isEmpty ? old.arrTime : s.arrTime,
        depPlace: keepStops || s.depPlace.isEmpty ? old.depPlace : s.depPlace,
        arrPlace: keepStops || s.arrPlace.isEmpty ? old.arrPlace : s.arrPlace,
        stops: keepStops ? old.stops : s.stops,
        doneDate: s.doneDate ?? old.doneDate,
        doneTime: s.doneTime ?? old.doneTime,
        seenAt: s.seenAt.isEmpty ? old.seenAt : s.seenAt,
      );
    }
    await db.insert('spx_scans', {
      'code': code,
      'card_date': next.cardDate,
      'dep_time': next.depTime,
      'arr_time': next.arrTime,
      'dep_place': next.depPlace,
      'arr_place': next.arrPlace,
      'stops': PendingTrip.encodeStops(next.stops),
      'done_date': next.doneDate,
      'done_time': next.doneTime,
      'seen_at': next.seenAt,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Gắn ngày "Đã giao hàng" từ màn Thông tin nhiệm vụ vào thẻ đã quét. Trả về mã đã gắn.
  static Future<String?> applyDetailToScans(SpxMissionDetail d, {String? lastCode}) async {
    if (d.deliveredDate == null) return null;
    final code = matchDetailToScan(d, await spxScans(), lastCode: lastCode);
    if (code == null) return null;
    await db.update('spx_scans', {'done_date': d.deliveredDate, 'done_time': d.deliveredTime ?? ''}, where: 'code=?', whereArgs: [code]);
    return code;
  }

  static DateFix _fixFrom(Map m) => DateFix(
        id: m['id'] as int?,
        tripId: (m['trip_id'] as num).toInt(),
        code: '${m['code'] ?? ''}',
        oldDate: '${m['old_date']}',
        newDate: '${m['new_date']}',
        fixedAt: '${m['fixed_at'] ?? ''}',
        undone: (m['undone'] as num? ?? 0) != 0,
      );

  static Future<List<DateFix>> dateFixes() async => (await db.query('trip_date_fixes', orderBy: 'id DESC')).map(_fixFrom).toList();

  /// Đổi ngày một chuyến trong sổ, ghi lại ngày cũ để Hoàn tác. Chỉ đổi cột date.
  static Future<DateFix?> fixTripDate(int tripId, String newDate, {String code = ''}) async {
    return db.transaction((tx) async {
      final r = await tx.query('trips', columns: ['date'], where: 'id=?', whereArgs: [tripId], limit: 1);
      if (r.isEmpty) return null;
      final old = '${r.first['date']}';
      if (normYmd(old) == newDate) return null;
      await tx.update('trips', {'date': newDate}, where: 'id=?', whereArgs: [tripId]);
      final now = DateTime.now().toIso8601String();
      final id = await tx.insert('trip_date_fixes', {'trip_id': tripId, 'code': code, 'old_date': old, 'new_date': newDate, 'fixed_at': now, 'undone': 0});
      return DateFix(id: id, tripId: tripId, code: code, oldDate: old, newDate: newDate, fixedAt: now);
    });
  }

  /// Trả ngày cũ. Chỉ đổi lại nếu chuyến vẫn đang mang ngày đã sửa (không đè thay đổi tay sau đó).
  static Future<bool> undoDateFix(int fixId) async {
    return db.transaction((tx) async {
      final r = await tx.query('trip_date_fixes', where: 'id=?', whereArgs: [fixId], limit: 1);
      if (r.isEmpty) return false;
      final f = _fixFrom(r.first);
      if (f.undone) return false;
      final t = await tx.query('trips', columns: ['date'], where: 'id=?', whereArgs: [f.tripId], limit: 1);
      var ok = false;
      if (t.isNotEmpty && normYmd('${t.first['date']}') == normYmd(f.newDate)) {
        await tx.update('trips', {'date': f.oldDate}, where: 'id=?', whereArgs: [f.tripId]);
        ok = true;
      }
      await tx.update('trip_date_fixes', {'undone': 1}, where: 'id=?', whereArgs: [fixId]);
      return ok;
    });
  }

  /// Nút Thêm ở Đối chiếu: đưa thẻ SPX vào Chuyến chờ (ngày = ngày tính) để anh chọn giá rồi lưu.
  static Future<bool> addPendingFromScan(SpxScan s) async {
    if (await codeExists(s.code)) return false;
    final stops = s.stops.isNotEmpty ? s.stops : [SpxStop(time: s.depTime, name: s.depPlace), if (s.arrPlace.isNotEmpty) SpxStop(time: s.arrTime, name: s.arrPlace)];
    final existing = await pendingByCode(s.code);
    if (existing != null && existing.id != null) {
      await db.update('pending_trips', {'status': 'pending', 'date': s.effectiveDate}, where: 'id=?', whereArgs: [existing.id]);
      return true;
    }
    await db.insert('pending_trips', {
      'code': s.code,
      'date': s.effectiveDate,
      'dep_time': s.depTime,
      'dep_place': s.depPlace,
      'arr_time': s.arrTime,
      'arr_place': s.arrPlace,
      'stations': '${namedStopCount(stops)} Trạm',
      'stops': PendingTrip.encodeStops(stops),
      'raw_text': '',
      'captured_at': DateTime.now().toIso8601String(),
      'status': 'pending',
    });
    return true;
  }

  static const _hubSql = 'CREATE TABLE IF NOT EXISTS hubs(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, lat REAL, lng REAL, note TEXT, region TEXT)';

  static String tripKey(Map t) => '${t['note'] ?? ''}'.trim().isNotEmpty
      ? 'C:${'${t['note']}'.trim().toUpperCase()}|${t['date']}|${t['from_pts']}|${t['to_pts']}'
      : 'E:${t['date']}|${t['from_pts']}|${t['to_pts']}|${t['price']}';
  static String fuelKey(Map f) => '${f['date']}|${(f['liters'] as num).toDouble()}|${(f['km'] as num).toDouble()}';

  /// Xoá chuyến trùng (cùng mã trip; không mã thì cùng ngày+điểm+giá) và xăng trùng (cùng ngày+lít+km). Giữ bản đầu tiên.
  static Future<(int, int)> dedupe(DatabaseExecutor d) async {
    var nt = 0, nf = 0;
    final seen = <String>{};
    for (final t in await d.query('trips', orderBy: 'id')) {
      if (!seen.add(tripKey(t))) { await d.delete('trips', where: 'id=?', whereArgs: [t['id']]); nt++; }
    }
    seen.clear();
    for (final f in await d.query('fuel', orderBy: 'id')) {
      if (!seen.add(fuelKey(f))) { await d.delete('fuel', where: 'id=?', whereArgs: [f['id']]); nf++; }
    }
    return (nt, nf);
  }

  /// Mã trip đã tồn tại ở chuyến khác? Khớp mã LT… cả khi ghi chú kèm giờ (vd. "LT0QBT545OZZ2 · 10:00–12:20").
  static Future<bool> codeExists(String code, {int? exceptId}) async {
    final raw = code.trim();
    if (raw.isEmpty) return false;
    final want = (tripCodeOf(raw) ?? raw).toUpperCase();
    final r = await db.rawQuery('SELECT note FROM trips WHERE id IS NOT ?', [exceptId]);
    for (final row in r) {
      final n = '${row['note'] ?? ''}'.trim();
      if (n.isEmpty) continue;
      if ((tripCodeOf(n) ?? n).toUpperCase() == want) return true;
    }
    return false;
  }

  static String _normCode(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return '';
    return (tripCodeOf(t) ?? t).toUpperCase();
  }

  static Future<bool> isCodeNotified(String code) async {
    final c = _normCode(code);
    if (c.isEmpty) return false;
    final r = await db.query('notified_trip_codes', where: 'UPPER(code)=?', whereArgs: [c], limit: 1);
    return r.isNotEmpty;
  }

  /// Đã có trong sổ, bảng chờ (mọi trạng thái, kể cả bỏ qua), hoặc đã báo.
  static Future<bool> isCodeKnown(String code) async {
    final c = _normCode(code);
    if (c.isEmpty) return false;
    if (await codeExists(c)) return true;
    if (await pendingByCode(c) != null) return true;
    return isCodeNotified(c);
  }

  /// Các mã chưa từng thấy — chỉ những mã này mới được báo.
  static Future<List<String>> codesToNotify(Iterable<String> codes) async {
    final out = <String>[];
    final seen = <String>{};
    for (final raw in codes) {
      final c = _normCode(raw);
      if (c.isEmpty || !seen.add(c)) continue;
      if (await isCodeKnown(c)) continue;
      out.add(c);
    }
    return out;
  }

  static Future<void> markCodesNotified(Iterable<String> codes) async {
    final now = DateTime.now().toIso8601String();
    for (final raw in codes) {
      final c = _normCode(raw);
      if (c.isEmpty) continue;
      await db.insert('notified_trip_codes', {'code': c, 'notified_at': now}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  static Future<List<String>> allKnownTripCodes() async {
    final s = <String>{};
    for (final r in await db.query('trips', columns: ['note'])) {
      final c = _normCode('${r['note'] ?? ''}');
      if (c.isNotEmpty) s.add(c);
    }
    for (final r in await db.query('pending_trips', columns: ['code'])) {
      final c = _normCode('${r['code'] ?? ''}');
      if (c.isNotEmpty) s.add(c);
    }
    for (final r in await db.query('notified_trip_codes', columns: ['code'])) {
      final c = '${r['code'] ?? ''}'.trim().toUpperCase();
      if (c.isNotEmpty) s.add(c);
    }
    return s.toList();
  }

  static const _phoneSql = 'CREATE TABLE IF NOT EXISTS phones(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, note TEXT, contacts TEXT)';
  static String key(Object? s) => '${s ?? ''}'.trim().toLowerCase();

  /// Tên hub mẫu mà người dùng đã xoá (để không thêm lại).
  static Future<Set<String>> _seedDeleted() async => (await get('hub_seed_deleted')).split('\n').where((e) => e.isNotEmpty).toSet();

  /// Mỗi lần mở app: thêm các hub mẫu CHƯA có (theo tên, không phân biệt hoa thường).
  /// Không sửa/xoá hub của người dùng; hub mẫu người dùng đã xoá sẽ không bị thêm lại.
  /// Bản mới: thêm hub nội vùng từ CSV + HCM Mega SOC; gán cột region.
  static Future<int> seedHubs() async {
    final have = (await db.query('hubs', columns: ['name'])).map((e) => key(e['name'])).toSet();
    final deleted = await _seedDeleted();
    if (await get('hub_seed_v') == '1' && await get('hub_seed_deleted_init') != '1') {
      // Bản 1.0.8 seed một lần: hub mẫu đang thiếu nghĩa là người dùng đã xoá.
      for (final h in hubSeed) { if (!have.contains(key(h.$1))) deleted.add(key(h.$1)); }
      await set('hub_seed_deleted', deleted.join('\n'));
    }
    await set('hub_seed_deleted_init', '1');
    var added = 0;
    final b = db.batch();
    void addOne(String name, double? lat, double? lng, String addr, String link) {
      final k = key(name);
      if (deleted.contains(k) || !have.add(k)) return;
      final note = [addr, if (lat == null) link].where((e) => e.isNotEmpty).join('\n');
      b.insert('hubs', {'name': name, 'lat': lat, 'lng': lng, 'note': note, 'region': classifyHubRegion(name)});
      b.rawInsert('INSERT OR IGNORE INTO places(name, uses) VALUES(?, 0)', [name]);
      added++;
    }
    for (final h in hubSeed) { addOne(h.$1, h.$2, h.$3, h.$4, h.$5); }
    for (final h in hubSeedVung) { addOne(h.$1, h.$2, h.$3, h.$4, h.$5); }
    await b.commit(noResult: true);
    added += await ensureMegaSoc();
    // Backfill region (máy cũ / hub tự thêm chưa có region).
    for (final r in await db.query('hubs')) {
      final reg = '${r['region'] ?? ''}'.trim();
      if (reg.isEmpty) {
        await db.update('hubs', {'region': classifyHubRegion('${r['name']}')}, where: 'id=?', whereArgs: [r['id']]);
      }
    }
    await set('hub_seed_v', '3');
    return added;
  }

  /// Thêm HCM Mega SOC vào Nội thành nếu chưa có; nếu đã có thì chỉ gắn region nội thành (không đè toạ độ/SĐT).
  static Future<int> ensureMegaSoc() async {
    const name = 'HCM Mega SOC';
    const lat = 10.92086984908642;
    const lng = 106.54956731965497;
    const link = 'https://maps.app.goo.gl/Knmwscmi6pUzUnwd7';
    final rows = await db.query('hubs', where: "LOWER(TRIM(name))=?", whereArgs: ['hcm mega soc']);
    if (rows.isEmpty) {
      await db.insert('hubs', {
        'name': name,
        'lat': lat,
        'lng': lng,
        'note': "Kho HCM Mega SOC - SPX Express, Củ Chi\n$link",
        'region': kRegionNoiThanh,
      });
      await db.rawInsert('INSERT OR IGNORE INTO places(name, uses) VALUES(?, 0)', [name]);
      return 1;
    }
    await db.update('hubs', {'region': kRegionNoiThanh}, where: 'id=?', whereArgs: [rows.first['id']]);
    return 0;
  }

  /// Mỗi lần mở app: hub nào trong Vị trí Hub (mẫu hoặc tự thêm) chưa có trong Số ĐT Hub thì thêm (SĐT trống).
  /// Không ghi đè SĐT đã có; tên người dùng đã xoá khỏi Số ĐT Hub sẽ không thêm lại.
  static Future<int> syncPhones([Map<String, String> known = const {}]) async {
    final have = (await db.query('phones', columns: ['name'])).map((e) => key(e['name'])).toSet();
    final deleted = (await get('phone_deleted')).split('\n').where((e) => e.isNotEmpty).toSet();
    var added = 0;
    final b = db.batch();
    for (final h in await db.query('hubs', columns: ['name'])) {
      final n = '${h['name'] ?? ''}'.trim(), k = key(n);
      if (k.isEmpty || deleted.contains(k) || !have.add(k)) continue;
      b.insert('phones', {'name': n, 'phone': known[n] ?? '', 'note': ''});
      added++;
    }
    await b.commit(noResult: true);
    return added;
  }

  static Future<List<Map<String, Object?>>> phones() => db.query('phones', orderBy: 'name COLLATE NOCASE');
  static Future<void> savePhone(Map<String, Object?> h) async {
    h = Map.of(h);
    if (h['contacts'] is List<Contact>) {
      final cs = h['contacts'] as List<Contact>;
      h['contacts'] = encodeContacts(cs);
      h['phone'] = cs.where((c) => c.phone.isNotEmpty).map((c) => c.phone).join(', ');
    }
    h['id'] == null ? await db.insert('phones', Map.of(h)..remove('id')) : await db.update('phones', h, where: 'id=?', whereArgs: [h['id']]);
    await db.rawInsert('INSERT OR IGNORE INTO places(name, uses) VALUES(?, 0)', [h['name']]);
  }
  static Future<void> deletePhone(int id) async {
    final r = await db.query('phones', where: 'id=?', whereArgs: [id]);
    await db.delete('phones', where: 'id=?', whereArgs: [id]);
    if (r.isNotEmpty) await set('phone_deleted', ({...(await get('phone_deleted')).split('\n').where((e) => e.isNotEmpty), key(r.first['name'])}).join('\n'));
  }

  /// So khớp danh sách nhập theo tên: trả về (mới, thay đổi[(cũ, mới)]).
  static (List<Map<String, Object?>>, List<(Map<String, Object?>, Map<String, Object?>)>) diff(List<Map<String, Object?>> mine, List<Map<String, Object?>> inc, List<String> fields) {
    final byName = {for (final m in mine) key(m['name']): m};
    final add = <Map<String, Object?>>[];
    final chg = <(Map<String, Object?>, Map<String, Object?>)>[];
    final seen = <String>{};
    for (final r in inc) {
      final k = key(r['name']);
      if (k.isEmpty || !seen.add(k)) continue;
      final old = byName[k];
      if (old == null) { add.add(r); continue; }
      bool same(String f) { final a = old[f], b = r[f]; if (a is num || b is num) { return a is num && b is num ? (a - b).abs() < 1e-7 : '${a ?? ''}'.trim() == '${b ?? ''}'.trim(); } return '${a ?? ''}'.trim() == '${b ?? ''}'.trim(); }
      if (fields.any((f) => (r[f] != null && '${r[f]}'.trim().isNotEmpty) && !same(f))) chg.add((old, r));
    }
    return (add, chg);
  }

  static Future<List<Map<String, Object?>>> hubs() => db.query('hubs', orderBy: 'name COLLATE NOCASE');
  static Future<void> saveHub(Map<String, Object?> h) async {
    h = Map.of(h);
    final reg = '${h['region'] ?? ''}'.trim();
    if (reg.isEmpty) h['region'] = classifyHubRegion('${h['name'] ?? ''}');
    h['id'] == null ? await db.insert('hubs', Map.of(h)..remove('id')) : await db.update('hubs', h, where: 'id=?', whereArgs: [h['id']]);
    await db.rawInsert('INSERT OR IGNORE INTO places(name, uses) VALUES(?, 0)', [h['name']]);
  }
  static Future<void> deleteHub(int id) async {
    final r = await db.query('hubs', where: 'id=?', whereArgs: [id]);
    await db.delete('hubs', where: 'id=?', whereArgs: [id]);
    if (r.isEmpty) return;
    final k = key(r.first['name']);
    if (hubSeed.any((h) => key(h.$1) == k) || hubSeedVung.any((h) => key(h.$1) == k)) await set('hub_seed_deleted', ({...await _seedDeleted(), k}).join('\n'));
  }

  /// Giới hạn sửa vị trí: tối đa [kLocEditsPerMonth] lần / hub / tháng. Lưu ở settings 'loc_edit:<hub>' = 'YYYY-MM:n'.
  static Future<bool> useLocEdit(Object? hubName) async {
    final k = 'loc_edit:${key(hubName)}';
    final (ok, v) = locEditStep(await get(k), DateTime.now());
    if (ok) await set(k, v);
    return ok;
  }
  static Future<int> locEditsLeft(Object? hubName) async {
    final s = await get('loc_edit:${key(hubName)}');
    final m = DateTime.now().toIso8601String().substring(0, 7);
    final p = s.split(':');
    return kLocEditsPerMonth - (p.length == 2 && p[0] == m ? int.tryParse(p[1]) ?? 0 : 0);
  }

  static Future<String> get(String k, [String def = '']) async {
    final r = await db.query('settings', where: 'k=?', whereArgs: [k]);
    return r.isEmpty ? def : '${r.first['v']}';
  }
  static Future<void> set(String k, String v) => db.insert('settings', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);

  static Future<List<Band>> bands() async => (await db.query('bands', orderBy: 'vehicle, route, id')).map(Band.from).toList();
  static Future<void> saveBand(Band b) async {
    if (b.id == null) { await db.insert('bands', b.toMap()..remove('id')); } else { await db.update('bands', b.toMap(), where: 'id=?', whereArgs: [b.id]); }
    await recomputeAll();
  }
  static Future<void> deleteBand(int id) async { await db.delete('bands', where: 'id=?', whereArgs: [id]); await recomputeAll(); }

  static Future<int> computePrice(Trip t, List<Band> bs, int ghepDi, int ghepDen) async {
    final b = bs.where((x) => x.id == t.bandId).firstOrNull;
    final extraFrom = (t.from.where((e) => e.trim().isNotEmpty).length - 1).clamp(0, 99);
    final extraTo = (t.to.where((e) => e.trim().isNotEmpty).length - 1).clamp(0, 99);
    return (b?.price ?? 0) + extraFrom * ghepDi + extraTo * ghepDen;
  }
  static Future<(int, int)> ghep() async => (int.tryParse(await get('gia_ghep_di', '30000')) ?? 30000, int.tryParse(await get('gia_ghep_den', '30000')) ?? 30000);

  static Future<void> recomputeAll() async {
    final bs = await bands();
    final (gd, gn) = await ghep();
    for (final t in await trips()) {
      await db.update('trips', {'price': await computePrice(t, bs, gd, gn)}, where: 'id=?', whereArgs: [t.id]);
    }
  }

  static Future<List<Trip>> trips() async => (await db.query('trips', orderBy: 'date DESC, id DESC')).map(Trip.from_).toList();
  /// Lưu chuyến. Chuyến MỚI trùng mã trip đã có trong sổ thì không thêm (trả về false) — chống nhân đôi.
  static Future<bool> saveTrip(Trip t) async {
    if (t.id == null && tripCodeOf(t.note) != null && await codeExists(t.note)) return false;
    final (gd, gn) = await ghep();
    t.price = await computePrice(t, await bands(), gd, gn);
    if (t.id == null) { await db.insert('trips', t.toMap()..remove('id')); } else { await db.update('trips', t.toMap(), where: 'id=?', whereArgs: [t.id]); }
    for (final pl in [...t.from, ...t.to].map((e) => e.trim()).where((e) => e.isNotEmpty)) {
      await db.rawInsert('INSERT INTO places(name, uses) VALUES(?,1) ON CONFLICT(name) DO UPDATE SET uses=uses+1', [pl]);
    }
    return true;
  }

  /// Nhóm chuyến trong sổ trùng mã trip (mọi tháng). Chỉ liệt kê, không tự xoá.
  static Future<List<List<Trip>>> duplicateCodeGroups() async => tripsTrungMa(await trips());

  /// Hoàn tác xoá: ghi lại đúng dòng cũ (cùng id, giá giữ nguyên).
  static Future<void> restoreTrip(Trip t) async {
    await db.insert('trips', t.toMap(), conflictAlgorithm: ConflictAlgorithm.abort);
    final c = tripCodeOf(t.note);
    if (c != null) await markCodesNotified([c]);
  }
  /// Xoá chuyến khỏi sổ. Nếu ghi chú có mã SPX và không còn chuyến nào khác giữ mã đó, gỡ mã khỏi bảng đã báo và bảng chờ (kể cả đã lưu/bỏ qua) để lần quét sau được thêm lại và báo. Trả về mã đã gỡ, hoặc null.
  static Future<String?> deleteTrip(int id) async {
    final rows = await db.query('trips', columns: ['note'], where: 'id=?', whereArgs: [id], limit: 1);
    final note = rows.isEmpty ? '' : '${rows.first['note'] ?? ''}';
    await db.delete('trips', where: 'id=?', whereArgs: [id]);
    final code = tripCodeOf(note)?.toUpperCase();
    if (code == null || code.isEmpty) return null;
    if (await codeExists(code)) return null;
    await forgetCapturedCode(code);
    return code;
  }

  /// iOS: dọn mã đọc nhầm O/0, I/1. Thẻ quét / chuyến chờ có mã không nằm trong sổ nhưng khoá trùng đúng
  /// một mã trong sổ là cùng chuyến đọc sai: xoá bản sai (kèm chuyến chờ, mã đã báo).
  static Future<int> healOcrCodes() async {
    final book = <String>{
      for (final t in await trips())
        if (tripCodeOf(t.note) != null) tripCodeOf(t.note)!.toUpperCase(),
    };
    String k(String c) => c.trim().toUpperCase().replaceAll('O', '0').replaceAll('I', '1');
    final byKey = <String, Set<String>>{};
    for (final c in book) {
      byKey.putIfAbsent(k(c), () => {}).add(c);
    }
    final stale = <String>{};
    final codes = [
      for (final r in await db.query('spx_scans', columns: ['code'])) '${r['code'] ?? ''}',
      for (final r in await db.query('pending_trips', columns: ['code'])) '${r['code'] ?? ''}',
    ];
    for (final raw in codes) {
      final c = raw.trim().toUpperCase();
      if (c.isEmpty || book.contains(c)) continue;
      final m = byKey[k(c)];
      if (m != null && m.length == 1) stale.add(c);
    }
    for (final c in stale) {
      await db.delete('spx_scans', where: 'UPPER(code)=?', whereArgs: [c]);
      await forgetCapturedCode(c);
    }
    return stale.length;
  }

  /// Gỡ mã khỏi bảng đã báo và mọi hàng chuyến chờ (pending/saved/skipped).
  static Future<void> forgetCapturedCode(String raw) async {
    final c = _normCode(raw);
    if (c.isEmpty) return;
    await db.delete('notified_trip_codes', where: 'UPPER(code)=?', whereArgs: [c]);
    await db.delete('pending_trips', where: 'UPPER(code)=?', whereArgs: [c]);
  }
  static Future<List<String>> places() async => (await db.query('places', orderBy: 'uses DESC')).map((e) => '${e['name']}').toList();

  static Future<List<Fuel>> fuels() async => (await db.query('fuel', orderBy: 'date DESC, id DESC')).map(Fuel.from).toList();
  static Future<void> saveFuel(Fuel f) async => f.id == null ? await db.insert('fuel', f.toMap()..remove('id')) : await db.update('fuel', f.toMap(), where: 'id=?', whereArgs: [f.id]);
  static Future<void> deleteFuel(int id) => db.delete('fuel', where: 'id=?', whereArgs: [id]);

  static Future<Map<String, dynamic>> exportAll() async => {
        'app': 'so_thu_nhap', 'version': 1,
        for (final t in _exportTables) t: t == 'settings' ? await db.query(t, where: "k NOT LIKE 'admin_%' AND k != 'hub_data_applied' AND k NOT LIKE 'check_tien_%'") : await db.query(t),
      };
  /// Nhận dạng file: định dạng của app này (có 'app') hoặc app Android cũ (trips có 'tripCode').
  static bool isOldFormat(Map<String, dynamic> d) => d['trips'] is List && (d['trips'] as List).isNotEmpty && (d['trips'] as List).first is Map && ((d['trips'] as List).first as Map).containsKey('tripCode');

  /// Nhập file app cũ. Trả về báo cáo ngắn.
  static Future<String> importOld(Map<String, dynamic> d) async {
    final bs = await bands();
    final (gd, gn) = await ghep();
    List<String> split(String? s) => (s ?? '').split('+').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    var inferred = 0, unknown = 0, added = 0, addedFuel = 0;
    final dupCodes = <String>{};
    var dupNoCode = 0, dupFuel = 0, skipped = 0;
    final sameCodeDiffTrip = <String>{};
    await db.transaction((tx) async {
      final seen = {for (final t in await tx.query('trips')) tripKey(t)};
      final codesSeen = {for (final t in await tx.query('trips')) '${t['note']}'.toUpperCase()}..remove('');
      final seenF = {for (final f in await tx.query('fuel')) fuelKey(f)};
      for (final m in (d['trips'] as List).cast<Map>()) {
        final veh = vehicles.contains(m['vehicleType']) ? '${m['vehicleType']}' : vehicles[0];
        final route = routeTypes.contains(m['regionType']) ? '${m['regionType']}' : 'Nội Thành';
        final from = [ '${m['fromLocation'] ?? ''}'.trim(), ...split(m['extraPickupLoc']) ].where((e) => e.isNotEmpty).toList();
        final to = [ '${m['toLocation'] ?? ''}'.trim(), ...split(m['extraDropLoc']) ].where((e) => e.isNotEmpty).toList();
        final opts = bs.where((b) => b.vehicle == veh && b.route == route).toList();
        Band? band;
        var inf = false;
        final dr = m['distanceRange'];
        if (dr != null && '$dr'.isNotEmpty) band = opts.where((b) => b.label.split(' ').first == '$dr').firstOrNull;
        if (band == null) {
          final base = ((m['amount'] as num?) ?? 0).toInt() - ((m['hasExtraPickup'] as num?) ?? 0).toInt() * gd - ((m['hasExtraDrop'] as num?) ?? 0).toInt() * gn;
          band = opts.where((b) => b.price == base).firstOrNull;
          inf = true;
        }
        final t = Trip(date: '${m['date']}', route: route, vehicle: veh, from: from.isEmpty ? [''] : from, to: to.isEmpty ? [''] : to, bandId: band?.id, note: '${m['tripCode'] ?? ''}');
        t.price = await computePrice(t, bs, gd, gn);
        if (!seen.add(tripKey(t.toMap()))) { t.note.isEmpty ? dupNoCode++ : dupCodes.add(t.note); skipped++; continue; }
        if (t.note.isNotEmpty && !codesSeen.add(t.note.toUpperCase())) sameCodeDiffTrip.add(t.note);
        await tx.insert('trips', t.toMap()..remove('id'));
        added++;
        if (inf) band != null ? inferred++ : unknown++;
        for (final pl in [...from, ...to]) {
          await tx.rawInsert('INSERT INTO places(name, uses) VALUES(?,1) ON CONFLICT(name) DO UPDATE SET uses=uses+1', [pl]);
        }
      }
      for (final f in ((d['fuel'] as List?) ?? []).cast<Map>()) {
        final row = {'date': '${f['date']}', 'liters': (f['liters'] as num).toDouble(), 'km': (f['km'] as num).toDouble()};
        if (!seenF.add(fuelKey(row))) { dupFuel++; continue; }
        await tx.insert('fuel', row);
        addedFuel++;
      }
      if (d['user_name'] != null) await tx.insert('settings', {'k': 'name', 'v': '${d['user_name']}'}, conflictAlgorithm: ConflictAlgorithm.replace);
      if (d['user_id'] != null) await tx.insert('settings', {'k': 'driver_id', 'v': '${d['user_id']}'}, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    lastDupCodes = dupCodes.toList()..sort();
    return 'Đã thêm $added chuyến, $addedFuel lần đổ xăng.'
        '${dupCodes.isNotEmpty || dupNoCode > 0 ? ' Bỏ qua $skipped chuyến trùng (${dupCodes.length} mã trip)' : ''}'
        '${dupFuel > 0 ? ', $dupFuel lần đổ xăng trùng' : ''}'
        '${sameCodeDiffTrip.isNotEmpty ? '. Lưu ý: mã trùng nhưng khác ngày/tuyến (vẫn giữ): ${sameCodeDiffTrip.join(', ')}' : ''}'
        '${inferred > 0 ? '. $inferred chuyến suy ra khoảng cách từ giá' : ''}${unknown > 0 ? ', $unknown chuyến chưa xác định khoảng cách' : ''}';
  }
  static List<String> lastDupCodes = [];

  static Future<void> importAll(Map<String, dynamic> data) async {
    await db.transaction((tx) async {
      for (final t in _exportTables) {
        if (data[t] is! List) continue;
        final keep = t == 'settings';
        await (keep ? tx.delete(t, where: "k NOT LIKE 'admin_%' AND k != 'hub_data_applied'") : tx.delete(t));
        for (final row in data[t]) {
          if (keep && ('${row['k']}'.startsWith('admin_') || row['k'] == 'hub_data_applied')) continue;
          await tx.insert(t, Map<String, Object?>.from(row), conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await dedupe(tx);
    });
    await seedNotifiedFromExisting(db);
    await recomputeAll();
  }

  /// CSV: vehicle,route,label,base_price  (giá gốc, Nội Thành tự x1.28). Hoặc JSON list cùng khoá.
  static Future<int> importBands(List<Map<String, dynamic>> rows, {bool replace = false}) async {
    if (replace) await db.delete('bands');
    var n = 0;
    for (final r in rows) {
      final price = int.tryParse('${r['base_price'] ?? r['price']}'.replaceAll(RegExp(r'[^0-9]'), ''));
      if (price == null) continue;
      await db.insert('bands', {'vehicle': '${r['vehicle']}'.trim(), 'route': '${r['route']}'.trim(), 'label': '${r['label']}'.trim(), 'base_price': price, 'placeholder': 0});
      n++;
    }

    await recomputeAll();
    return n;
  }

  static PendingTrip pendingFrom(Map m) => PendingTrip(
        id: m['id'] as int?,
        code: '${m['code']}',
        date: '${m['date'] ?? ''}',
        depTime: '${m['dep_time'] ?? ''}',
        depPlace: '${m['dep_place'] ?? ''}',
        arrTime: '${m['arr_time'] ?? ''}',
        arrPlace: '${m['arr_place'] ?? ''}',
        stations: '${m['stations'] ?? ''}',
        stops: PendingTrip.decodeStops('${m['stops'] ?? ''}'),
        rawText: '${m['raw_text'] ?? ''}',
        capturedAt: '${m['captured_at'] ?? ''}',
        status: '${m['status'] ?? 'pending'}',
      );

  static Future<List<PendingTrip>> pendingTrips({String status = 'pending'}) async =>
      (await db.query('pending_trips', where: 'status=?', whereArgs: [status], orderBy: 'date, id')).map(pendingFrom).toList();

  static Future<int> pendingCount({String status = 'pending'}) async =>
      Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM pending_trips WHERE status=?', [status])) ?? 0;

  static Future<PendingTrip?> pendingByCode(String code) async {
    final c = (tripCodeOf(code) ?? code).toUpperCase();
    if (c.isEmpty) return null;
    final r = await db.query('pending_trips', where: 'UPPER(code)=?', whereArgs: [c], limit: 1);
    return r.isEmpty ? null : pendingFrom(r.first);
  }

  /// iOS: anh chủ động chạm mặt sau để đọc lại. Chuyến đã lỡ bấm Bỏ qua (chưa có trong sổ) thì đưa về Chuyến chờ,
  /// lấy trạm/giờ/ngày mới đọc. true nếu đã đưa về.
  static Future<bool> revivePendingTrip(SpxParsedTrip t) async {
    if (await codeExists(t.code)) return false;
    final p = await pendingByCode(t.code);
    if (p == null || p.id == null || p.status == 'pending') return false;
    // Giữ bản đủ điểm đã đọc trước (vd. từ màn chi tiết); thẻ ngoài danh sách chỉ thấy điểm đầu/cuối.
    final keepOld = !p.isIncomplete || namedStopCount(p.effectiveStops) > namedStopCount(t.stops);
    await updatePending(keepOld
        ? p.copyWith(status: 'pending', date: t.date, capturedAt: DateTime.now().toIso8601String())
        : p.copyWith(
            status: 'pending',
            date: t.date,
            stops: t.stops,
            stations: t.stations.isEmpty ? p.stations : t.stations,
            depPlace: t.depPlace,
            arrPlace: t.arrPlace,
            capturedAt: DateTime.now().toIso8601String(),
          ));
    return true;
  }

  /// true nếu đã thêm mới hoặc bổ sung điểm cho chuyến chờ còn thiếu; false nếu trùng mã.
  static Future<bool> addPendingTrip(SpxParsedTrip t) async {
    if (t.code.isEmpty || namedStopCount(t.stops) < 1) return false;
    if (await codeExists(t.code)) return false;
    final existing = await pendingByCode(t.code);
    if (existing != null) {
      if (existing.status != 'pending' || !existing.isIncomplete) return false;
      final oldN = namedStopCount(existing.effectiveStops);
      final newN = namedStopCount(t.stops);
      if (newN <= oldN) return false;
      if (!pendingMatchesDetail(existing.effectiveStops, [for (final s in t.stops) s.name]) &&
          !pendingMatchesDetail(t.stops, [for (final s in existing.effectiveStops) s.name])) {
        return false;
      }
      final longer = newN >= oldN ? t.stops : existing.effectiveStops;
      await updatePending(existing.copyWith(
        stops: longer,
        stations: t.stations.isEmpty ? existing.stations : t.stations,
      ));
      return true;
    }
    final stops = t.stops;
    await db.insert('pending_trips', {
      'code': t.code,
      'date': t.date,
      'dep_time': t.depTime,
      'dep_place': t.depPlace,
      'arr_time': t.arrTime,
      'arr_place': t.arrPlace,
      'stations': t.stations,
      'stops': PendingTrip.encodeStops(stops),
      'raw_text': t.rawText,
      'captured_at': DateTime.now().toIso8601String(),
      'status': 'pending',
    });
    return true;
  }

  static Future<void> skipPending(int id) async {
    await db.update('pending_trips', {'status': 'skipped'}, where: 'id=?', whereArgs: [id]);
  }

  static Future<void> markPendingSaved(int id) async {
    await db.update('pending_trips', {'status': 'saved'}, where: 'id=?', whereArgs: [id]);
  }

  static Future<void> updatePending(PendingTrip t) async {
    if (t.id == null) return;
    await db.update('pending_trips', t.toMap()..remove('id'), where: 'id=?', whereArgs: [t.id]);
  }

  /// Nâng tên trạm bị cắt bằng màn Thông tin nhiệm vụ. [code] = mã thẻ vừa mở (có thể null, khi đó khớp theo tiền tố tên).
  static Future<PendingTrip?> upgradePendingFromDetail(SpxMissionDetail detail, {String? code}) async {
    PendingTrip? row;
    if (code != null && code.trim().isNotEmpty) {
      // Chuyến đã có trong sổ: bỏ qua, không đụng tới.
      if (await codeExists(code)) return null;
      row = await pendingByCode(code);
    }
    if (row == null) {
      final all = await pendingTrips();
      for (final p in all) {
        if (p.status != 'pending') continue;
        if (pendingMatchesDetail(p.effectiveStops, detail.names)) { row = p; break; }
      }
    }
    if (row == null || row.id == null) return null;
    if (await codeExists(row.code)) return null;
    final merged = mergeStopsWithDetail(row.stops, detail.names);
    final next = row.copyWith(stops: merged, depPlace: merged.isEmpty ? row.depPlace : merged.first.name, arrPlace: merged.length < 2 ? row.arrPlace : merged.last.name);
    await updatePending(next);
    return next;
  }
}

class PendingTrip {
  final int? id;
  final String code, date, depTime, depPlace, arrTime, arrPlace, stations, rawText, capturedAt, status;
  final List<SpxStop> stops;
  const PendingTrip({
    this.id,
    required this.code,
    this.date = '',
    this.depTime = '',
    this.depPlace = '',
    this.arrTime = '',
    this.arrPlace = '',
    this.stations = '',
    this.stops = const [],
    this.rawText = '',
    this.capturedAt = '',
    this.status = 'pending',
  });

  List<SpxStop> get effectiveStops {
    if (stops.length >= 2) return stops;
    return [
      SpxStop(time: depTime, name: depPlace),
      if (arrPlace.isNotEmpty || arrTime.isNotEmpty) SpxStop(time: arrTime, name: arrPlace),
    ];
  }

  int get expectedStations => expectedStationCount(stations, namedStopCount(effectiveStops));
  int get missingCount => missingStopCount(effectiveStops, stations);
  bool get isIncomplete => missingCount > 0;
  int get ghepCount => ghepStopCount(effectiveStops, stations);
  String get routeText => effectiveStops.map((s) => s.name).where((n) => n.trim().isNotEmpty).join(' → ');

  PendingTrip copyWith({
    int? id,
    String? code,
    String? date,
    String? depTime,
    String? depPlace,
    String? arrTime,
    String? arrPlace,
    String? stations,
    List<SpxStop>? stops,
    String? rawText,
    String? capturedAt,
    String? status,
  }) {
    final s = stops ?? this.stops;
    final st = stations ?? this.stations;
    final incomplete = isIncompleteStops(s, st);
    return PendingTrip(
      id: id ?? this.id,
      code: code ?? this.code,
      date: date ?? this.date,
      depTime: depTime ?? (s.isNotEmpty ? s.first.time : this.depTime),
      depPlace: depPlace ?? (s.isNotEmpty ? s.first.name : this.depPlace),
      arrTime: arrTime ?? (incomplete ? '' : (s.length > 1 ? s.last.time : this.arrTime)),
      arrPlace: arrPlace ?? (incomplete ? '' : (s.length > 1 ? s.last.name : this.arrPlace)),
      stations: st,
      stops: s,
      rawText: rawText ?? this.rawText,
      capturedAt: capturedAt ?? this.capturedAt,
      status: status ?? this.status,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'code': code,
        'date': date,
        'dep_time': effectiveStops.isEmpty ? depTime : effectiveStops.first.time,
        'dep_place': effectiveStops.isEmpty ? depPlace : effectiveStops.first.name,
        'arr_time': isIncomplete ? '' : (effectiveStops.length < 2 ? arrTime : effectiveStops.last.time),
        'arr_place': isIncomplete ? '' : (effectiveStops.length < 2 ? arrPlace : effectiveStops.last.name),
        'stations': stations,
        'stops': encodeStops(effectiveStops),
        'raw_text': rawText,
        'captured_at': capturedAt,
        'status': status,
      };

  /// Nơi đi chính + các điểm ghép vào nơi đến (điểm chính = trạm cuối).
  List<String> get fromPoints => effectiveStops.isEmpty ? [depPlace] : [effectiveStops.first.name];
  List<String> get toPoints {
    if (isIncomplete) return arrPlace.isEmpty ? const [] : [arrPlace];
    final s = effectiveStops;
    if (s.length <= 1) return [arrPlace];
    final last = s.last.name;
    final mid = [for (var i = 1; i < s.length - 1; i++) s[i].name];
    return [last, ...mid];
  }

  static String encodeStops(List<SpxStop> stops) => jsonEncode([for (final s in stops) s.toJson()]);
  static List<SpxStop> decodeStops(String raw) {
    if (raw.trim().isEmpty) return const [];
    try {
      final v = jsonDecode(raw);
      if (v is List) return [for (final e in v) if (e is Map) SpxStop.fromJson(e)];
    } catch (_) {}
    return const [];
  }
}

const kLocEditsPerMonth = 2;
const kLocLimitMsg = 'Đã sửa vị trí 2 lần trong tháng này';

/// (được phép?, giá trị lưu mới) cho 1 lần sửa vị trí vào thời điểm [now].
(bool, String) locEditStep(String stored, DateTime now) {
  final m = now.toIso8601String().substring(0, 7);
  final p = stored.split(':');
  final n = p.length == 2 && p[0] == m ? int.tryParse(p[1]) ?? 0 : 0;
  if (n >= kLocEditsPerMonth) return (false, stored);
  return (true, '$m:${n + 1}');
}
