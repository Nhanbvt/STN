import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/check_tien_match.dart';
import 'package:so_thu_nhap/check_tien_models.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/main.dart' show Home;
import 'package:so_thu_nhap/doi_chieu.dart';
import 'package:so_thu_nhap/doi_chieu_page.dart';
import 'package:so_thu_nhap/spx_capture.dart';
import 'package:so_thu_nhap/spx_parser.dart';
import 'package:so_thu_nhap/spx_pending.dart';

/// Tab Đã giao hàng (giả lập): thẻ 1 chạy qua đêm 29→30/11, thẻ 2 trong ngày.
const deliveredTab = '''
Cần giao (0)
Đã giao hàng (88)
29/11/2026
LT0DCTEST00012
22:00
01:20
BD B Mega SOC
HCM D12 Hub
2 Trạm
29/11/2026
LT0DCTEST00023
16:00
18:20
BD B Mega SOC
HCM D12 Hub
2 Trạm
28/11/2026
LT0DCTEST00034
10:00
12:10
GV Pham Van Chieu Hub
BD A Mega SOC
2 Trạm
''';

/// Thông tin nhiệm vụ: "Đã giao hàng HH:MM DD-MM-YYYY" trên một dòng.
const detailOneLine = '''
Thông tin nhiệm vụ
Đã giao hàng 14:40 30-11-2026
1
BD B Mega SOC
2
HCM D12 Hub
''';

Trip so(String code, String date, {int price = 176640, int? id}) => Trip(
    id: id, date: date, route: 'Nội Thành', from: ['BD B Mega SOC'], to: ['HCM D12 Hub'], price: price, note: code.isEmpty ? '' : '$code · 10:00–12:00', vehicle: vehicles[0]);

Future<int> ins(Trip t) => DB.db.insert('trips', t.toMap()..remove('id'));

void main() {
  group('phân tích thẻ Đã giao hàng và ngày hoàn thành', () {
    test('màn tab Đã giao hàng là danh sách; đọc mã, ngày thẻ, giờ, nơi', () {
      expect(isLineHaulList(deliveredTab), isTrue);
      final cards = parseSpxScreen(deliveredTab, now: DateTime(2026, 11, 30));
      expect(cards.map((e) => e.code), ['LT0DCTEST00012', 'LT0DCTEST00023', 'LT0DCTEST00034']);
      final s = SpxScan.fromParsed(cards.first);
      expect(s.cardDate, '2026-11-29');
      expect(s.depTime, '22:00');
      expect(s.arrTime, '01:20');
      expect(s.depPlace, 'BD B Mega SOC');
      expect(s.arrPlace, 'HCM D12 Hub');
      expect(s.confirmed, isFalse);
      // Chưa mở chi tiết: ngày thẻ + giờ đến qua đêm => 30/11.
      expect(s.effectiveDate, '2026-11-30');
      expect(SpxScan.fromParsed(cards[1]).effectiveDate, '2026-11-29');
    });

    test('Thông tin nhiệm vụ một dòng "Đã giao hàng 14:40 30-11-2026"', () {
      final d = parseSpxMissionDetail(detailOneLine)!;
      expect(d.deliveredDate, '2026-11-30');
      expect(d.deliveredTime, '14:40');
      expect(d.names, ['BD B Mega SOC', 'HCM D12 Hub']);
    });

    test('ngày hoàn thành thắng ngày thẻ: chạy 29/11, hoàn thành 30/11 => 30/11', () {
      final s = SpxScan(code: 'LT0DCTEST00023', cardDate: '2026-11-29', depTime: '16:00', arrTime: '18:20', doneDate: '2026-11-30', doneTime: '14:40');
      expect(s.confirmed, isTrue);
      expect(s.effectiveDate, '2026-11-30');
    });

    test('gắn chi tiết vào đúng thẻ: ưu tiên lastCode, mơ hồ thì bỏ qua', () {
      final cards = [for (final c in parseSpxScreen(deliveredTab, now: DateTime(2026, 11, 30))) SpxScan.fromParsed(c)];
      final d = parseSpxMissionDetail(detailOneLine)!;
      // Hai thẻ cùng tuyến BD B → D12, đều chưa có ngày giao: không có lastCode thì không đoán.
      expect(matchDetailToScan(d, cards), isNull);
      expect(matchDetailToScan(d, cards, lastCode: 'lt0dctest00023'), 'LT0DCTEST00023');
      // Một thẻ đã có ngày giao: thẻ còn lại là thẻ duy nhất mở.
      final withOne = [cards[0].copyWith(doneDate: '2026-11-30', doneTime: '01:25'), cards[1], cards[2]];
      expect(matchDetailToScan(d, withOne), 'LT0DCTEST00023');
      // lastCode khác tuyến không được dùng.
      expect(matchDetailToScan(d, cards, lastCode: 'LT0DCTEST00034'), isNull);
    });
  });

  group('chia nhóm đối chiếu', () {
    final scans = [
      const SpxScan(code: 'LT0DCTEST00012', cardDate: '2026-11-29', depTime: '22:00', arrTime: '01:20', depPlace: 'BD B', arrPlace: 'D12'), // tính 30/11
      const SpxScan(code: 'LT0DCTEST00023', cardDate: '2026-11-29', doneDate: '2026-11-30', doneTime: '14:40'), // sổ ghi 29 => sai ngày
      const SpxScan(code: 'LT0DCTEST00034', cardDate: '2026-11-28'), // khớp
      const SpxScan(code: 'LT0DCTEST00045', cardDate: '2026-11-15'), // sổ chưa có => thiếu
      const SpxScan(code: 'LT0DCTEST00056', cardDate: '2026-11-30', doneDate: '2026-12-01'), // sổ ghi 30/11, SPX tính 01/12
      const SpxScan(code: 'LT0DCTEST00067', cardDate: '2026-10-31'), // tháng khác
    ];
    final trips = [
      so('LT0DCTEST00012', '2026-11-30', id: 1),
      so('LT0DCTEST00023', '2026-11-29', id: 2),
      so('LT0DCTEST00034', '2026-11-28', id: 3),
      so('LT0DCTEST00056', '2026-11-30', id: 4),
      so('LT0DCTEST00078', '2026-11-20', id: 5), // SPX chưa thấy
      so('', '2026-11-21', id: 6), // không mã: bỏ qua
      so('LT0DCTEST00067', '2026-10-31', id: 7),
    ];

    test('thiếu trong sổ / sai ngày / sổ có SPX chưa thấy / khớp', () {
      final r = doiChieu('2026-11', scans, trips);
      expect(r.scanned.map((e) => e.code), containsAll(['LT0DCTEST00012', 'LT0DCTEST00023', 'LT0DCTEST00034', 'LT0DCTEST00045']));
      expect(r.scanned, hasLength(4));
      expect(r.thieu.single.code, 'LT0DCTEST00045');
      expect(r.saiNgay.map((e) => e.scan.code), unorderedEquals(['LT0DCTEST00023', 'LT0DCTEST00056']));
      expect(r.soChuaThay.single.note, startsWith('LT0DCTEST00078'));
      expect(r.khop.map((e) => e.scan.code), unorderedEquals(['LT0DCTEST00012', 'LT0DCTEST00034']));
      expect(r.canXem, 3);
      expect(r.fromDate, '2026-11-15');
      expect(r.toDate, '2026-11-30');
    });

    test('tháng 12 thấy chuyến hoàn thành 01/12 là sai ngày (sổ ghi 30/11)', () {
      final r = doiChieu('2026-12', scans, trips);
      expect(r.scanned.single.code, 'LT0DCTEST00056');
      expect(r.saiNgay.single.trip.id, 4);
      expect(r.thieu, isEmpty);
    });
  });

  group('chỉ so trong khoảng đã quét', () {
    test('cuộn một phần: chuyến 01–02/11 là chưa quét tới, không phải SPX chưa thấy', () {
      final scans = [
        const SpxScan(code: 'LT0DCTEST00111', cardDate: '2026-11-25'),
        const SpxScan(code: 'LT0DCTEST00222', cardDate: '2026-11-30'),
      ];
      final trips = [
        so(' lt0dctest00111 ', '2026-11-25', id: 1), // khác hoa/thường, có khoảng trắng
        so('LT0DCTEST00222', '2026-11-30', id: 2),
        so('LT0DCTEST00333', '2026-11-01', id: 3),
        so('LT0DCTEST00444', '2026-11-02', id: 4),
        so('LT0DCTEST00555', '2026-11-27', id: 5), // trong khoảng, SPX không thấy
      ];
      final r = doiChieu('2026-11', scans, trips);
      expect(r.khop, hasLength(2));
      expect(r.soChuaThay.single.id, 5);
      expect(r.chuaQuetToi.map((e) => e.id), [3, 4]);
      expect(r.chuaQuetToiTruoc, hasLength(2));
      expect(r.cuonToiNgay, '2026-11-01');
      expect(r.canXem, 0);
    });
  });

  group('đồng bộ theo app tài xế (logic)', () {
    const scan = SpxScan(
      code: 'LT0DCTEST00023',
      cardDate: '2026-11-29',
      depTime: '16:00',
      arrTime: '18:20',
      depPlace: 'BD B Mega SOC',
      arrPlace: 'HCM D12 Hub',
      stops: [SpxStop(time: '16:00', name: 'BD B Mega SOC'), SpxStop(time: '18:20', name: 'HCM D12 Hub')],
      doneDate: '2026-11-30',
      doneTime: '14:40',
    );

    test('đề xuất đổi ngày, giờ, nơi; không đụng giá', () {
      final t = Trip(id: 9, date: '2026-11-29', route: 'Nội Thành', from: ['BD B'], to: ['D12'], price: 176640, note: 'LT0DCTEST00023 · 10:00–12:00', vehicle: vehicles[0]);
      final x = proposeSync(scan, t)!;
      expect(x.newDate, '2026-11-30');
      expect(x.newNote, 'LT0DCTEST00023 · 16:00–18:20');
      expect(x.newFrom, ['BD B Mega SOC']);
      expect(x.newTo, ['HCM D12 Hub']);
      expect(x.diffLines().first, 'Ngày: 29/11 → 30/11');
    });

    test('chuyến sổ chưa có mã: ghép theo ngày và điền mã; ghi chú cũ giữ lại', () {
      final r = doiChieu('2026-11', [scan], [
        Trip(id: 5, date: '2026-11-30', route: 'Nội Thành', from: ['BD B'], to: ['D12'], price: 176640, note: '', vehicle: vehicles[0]),
      ]);
      expect(r.thieu.single.code, 'LT0DCTEST00023');
      expect(r.goiYKhongMa['LT0DCTEST00023']!.id, 5);
      final all = proposeAll(r);
      expect(all.single.newNote, 'LT0DCTEST00023 · 16:00–18:20');
      final withNote = proposeSync(scan, Trip(id: 6, date: '2026-11-30', route: 'x', from: ['A'], to: ['B'], note: 'đi thay', vehicle: vehicles[0]))!;
      expect(withNote.newNote, 'LT0DCTEST00023 · 16:00–18:20 · đi thay');
    });

    test('hai chuyến không mã cùng ngày: lọc theo nơi; vẫn mơ hồ thì không gợi ý', () {
      final a = Trip(id: 1, date: '2026-11-30', route: 'x', from: ['BD B Mega SOC'], to: ['HCM D12 Hub'], note: '', vehicle: vehicles[0]);
      final b = Trip(id: 2, date: '2026-11-30', route: 'x', from: ['GV Hub'], to: ['BD A'], note: '', vehicle: vehicles[0]);
      expect(matchUncoded([scan], [a, b])['LT0DCTEST00023']!.id, 1);
      final c = Trip(id: 3, date: '2026-11-30', route: 'x', from: ['BD B Mega SOC'], to: ['HCM D12 Hub'], note: '', vehicle: vehicles[0]);
      expect(matchUncoded([scan], [a, c]), isEmpty);
    });

    test('tên trạm bị cắt thì giữ nơi cũ; mã khác thì không đề xuất', () {
      const cut = SpxScan(code: 'LT0DCTEST00023', cardDate: '2026-11-30', depTime: '10:00', arrTime: '12:00', stops: [SpxStop(time: '10:00', name: '51-HCM Go Vap/Pham …'), SpxStop(time: '12:00', name: 'HCM Mega SOC')]);
      final t = Trip(id: 1, date: '2026-11-29', route: 'x', from: ['GV'], to: ['Mega'], note: 'LT0DCTEST00023', vehicle: vehicles[0]);
      final x = proposeSync(cut, t)!;
      expect(x.newFrom, ['GV']);
      expect(x.newTo, ['Mega']);
      expect(proposeSync(cut, Trip(id: 2, date: '2026-11-29', route: 'x', from: ['A'], to: ['B'], note: 'LT0OTHER000001', vehicle: vehicles[0])), isNull);
    });
  });

  group('DB: quét, sửa ngày, hoàn tác, check tiền thấy ngày mới', () {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    late Directory dir;
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('stn_dc_');
      await databaseFactory.setDatabasesPath(dir.path);
      await DB.init();
    });
    tearDown(() async {
      await DB.db.close();
      dir.deleteSync(recursive: true);
    });

    test('quét tab Đã giao hàng lưu thẻ, chi tiết gắn ngày hoàn thành', () async {
      await ingestSpxText(deliveredTab);
      var scans = await DB.spxScans();
      expect(scans, hasLength(3));
      await ingestSpxText(detailOneLine, lastCode: 'LT0DCTEST00023');
      final s = (await DB.spxScan('LT0DCTEST00023'))!;
      expect(s.doneDate, '2026-11-30');
      expect(s.doneTime, '14:40');
      // Quét lại thẻ không làm mất ngày hoàn thành.
      await ingestSpxText(deliveredTab);
      expect((await DB.spxScan('LT0DCTEST00023'))!.doneDate, '2026-11-30');
      // Chuyến chờ cùng mã lấy ngày hoàn thành.
      expect((await DB.pendingByCode('LT0DCTEST00023'))!.date, '2026-11-30');
      scans = await DB.spxScans();
      expect(scans, hasLength(3));
    });

    test('Sửa ngày đổi ngày trong sổ, Check tiền hết lệch ngày; Hoàn tác trả lại', () async {
      await ins(so('LT0DCTEST00023', '2026-11-29'));
      await ins(so('', '2026-11-21', price: 198400));
      await DB.upsertSpxScan(const SpxScan(code: 'LT0DCTEST00023', cardDate: '2026-11-29', doneDate: '2026-11-30', doneTime: '14:40'));
      final cty = [const CompanyTrip(code: 'LT0DCTEST00023', date: '2026-11-30', fee: 176640)];

      var all = await DB.trips();
      var r = doiChieu('2026-11', await DB.spxScans(), all);
      expect(r.saiNgay, hasLength(1));
      var m = matchCompanyWithSo(cty, all.where((t) => t.date.startsWith('2026-11')).toList());
      expect(m.khop, hasLength(1));
      expect(m.saiNgay, hasLength(1), reason: 'đúng tiền sai ngày vẫn là khớp tiền, không phải lệch tiền');
      expect(m.lech, isEmpty);
      expect(m.khongMa, hasLength(1));

      final fix = await DB.fixTripDate(r.saiNgay.single.trip.id!, r.saiNgay.single.scan.effectiveDate, code: 'LT0DCTEST00023');
      expect(fix, isNotNull);
      expect(fix!.oldDate, '2026-11-29');
      all = await DB.trips();
      expect(all.firstWhere((t) => t.note.startsWith('LT0DCTEST00023')).date, '2026-11-30');
      final fixes = await DB.dateFixes();
      r = doiChieu('2026-11', await DB.spxScans(), all, fixes: fixes);
      expect(r.saiNgay, isEmpty);
      expect(r.khop, hasLength(1));
      expect(r.fixed.single.fix.newDate, '2026-11-30');
      m = matchCompanyWithSo(cty, all.where((t) => t.date.startsWith('2026-11')).toList());
      expect(m.saiNgay, isEmpty);
      expect(m.khop, hasLength(1));

      expect(await DB.undoDateFix(fix.id!), isTrue);
      all = await DB.trips();
      expect(all.firstWhere((t) => t.note.startsWith('LT0DCTEST00023')).date, '2026-11-29');
      r = doiChieu('2026-11', await DB.spxScans(), all, fixes: await DB.dateFixes());
      expect(r.saiNgay, hasLength(1));
      expect(r.fixed, isEmpty);
      expect(await DB.undoDateFix(fix.id!), isFalse, reason: 'không hoàn tác hai lần');
    });

    test('Hoàn tác không đè ngày anh đã đổi tay sau khi sửa', () async {
      await ins(so('LT0DCTEST00023', '2026-11-29'));
      final t = (await DB.trips()).single;
      final fix = (await DB.fixTripDate(t.id!, '2026-11-30', code: 'LT0DCTEST00023'))!;
      await DB.db.update('trips', {'date': '2026-11-27'}, where: 'id=?', whereArgs: [t.id]);
      expect(await DB.undoDateFix(fix.id!), isFalse);
      expect((await DB.trips()).single.date, '2026-11-27');
    });

    test('Đồng bộ tất cả: đổi ngày/giờ/nơi, điền mã, giữ giá; Hoàn tác trả nguyên', () async {
      await ins(Trip(date: '2026-11-29', route: 'Nội Thành', from: ['BD B'], to: ['D12'], price: 176640, note: 'LT0DCTEST00023 · 10:00–12:00', vehicle: vehicles[0], bandId: 3));
      await ins(Trip(date: '2026-11-30', route: 'Nội Thành', from: ['GV'], to: ['BD A'], price: 198400, note: '', vehicle: vehicles[0], bandId: 4));
      await DB.upsertSpxScan(const SpxScan(code: 'LT0DCTEST00023', cardDate: '2026-11-29', depTime: '16:00', arrTime: '18:20', depPlace: 'BD B Mega SOC', arrPlace: 'HCM D12 Hub', stops: [SpxStop(time: '16:00', name: 'BD B Mega SOC'), SpxStop(time: '18:20', name: 'HCM D12 Hub')], doneDate: '2026-11-30', doneTime: '14:40'));
      await DB.upsertSpxScan(const SpxScan(code: 'LT0DCTEST00099', cardDate: '2026-11-30', depTime: '08:00', arrTime: '10:10', depPlace: 'GV Pham Van Chieu Hub', arrPlace: 'BD A Mega SOC', stops: [SpxStop(time: '08:00', name: 'GV Pham Van Chieu Hub'), SpxStop(time: '10:10', name: 'BD A Mega SOC')]));
      final before = await DB.trips();
      var r = doiChieu('2026-11', await DB.spxScans(), before);
      final changes = proposeAll(r);
      expect(changes, hasLength(2));
      final batch = await DB.applyTripSyncs(changes);
      expect(batch, isNotNull);
      var after = await DB.trips();
      final a = after.firstWhere((t) => t.note.startsWith('LT0DCTEST00023'));
      expect(a.date, '2026-11-30');
      expect(a.note, 'LT0DCTEST00023 · 16:00–18:20');
      expect(a.from, ['BD B Mega SOC']);
      expect(a.price, 176640);
      expect(a.bandId, 3);
      final b = after.firstWhere((t) => t.note.startsWith('LT0DCTEST00099'));
      expect(b.price, 198400);
      expect(b.from, ['GV Pham Van Chieu Hub']);
      r = doiChieu('2026-11', await DB.spxScans(), after);
      expect(r.khop, hasLength(2));
      expect(r.canXem, 0);
      expect(await DB.allKnownTripCodes(), contains('LT0DCTEST00099'));
      expect((await DB.tripSyncLogs()).where((e) => e.batch == batch), hasLength(2));

      expect(await DB.undoTripSyncBatch(batch!), 2);
      after = await DB.trips();
      for (final o in before) {
        final n = after.firstWhere((e) => e.id == o.id);
        expect(n.toMap(), o.toMap());
      }
    });

    test('Đồng bộ bỏ qua chuyến đã đổi tay sau khi đề xuất; Hoàn tác không đè sửa tay', () async {
      await ins(Trip(date: '2026-11-29', route: 'Nội Thành', from: ['BD B'], to: ['D12'], price: 176640, note: 'LT0DCTEST00023', vehicle: vehicles[0]));
      const s = SpxScan(code: 'LT0DCTEST00023', cardDate: '2026-11-29', depTime: '16:00', arrTime: '18:20', doneDate: '2026-11-30');
      final t = (await DB.trips()).single;
      final x = proposeSync(s, t)!;
      await DB.db.update('trips', {'note': 'LT0DCTEST00023 · sửa tay'}, where: 'id=?', whereArgs: [t.id]);
      expect(await DB.applyTripSyncs([x]), isNull);
      expect((await DB.trips()).single.note, 'LT0DCTEST00023 · sửa tay');
      final y = proposeSync(s, (await DB.trips()).single)!;
      await DB.applyTripSyncs([y]);
      final log = (await DB.tripSyncLogs()).first;
      await DB.db.update('trips', {'date': '2026-11-28'}, where: 'id=?', whereArgs: [t.id]);
      expect(await DB.undoTripSync(log.id), isFalse);
      expect((await DB.trips()).single.date, '2026-11-28');
    });

    test('Thêm từ Đối chiếu đưa vào Chuyến chờ với ngày tính', () async {
      const s = SpxScan(code: 'LT0DCTEST00012', cardDate: '2026-11-29', depTime: '22:00', arrTime: '01:20', depPlace: 'BD B Mega SOC', arrPlace: 'HCM D12 Hub');
      expect(await DB.addPendingFromScan(s), isTrue);
      final pnd = (await DB.pendingTrips()).single;
      expect(pnd.code, 'LT0DCTEST00012');
      expect(pnd.date, '2026-11-30');
      await DB.skipPending(pnd.id!);
      expect(await DB.addPendingFromScan(s), isTrue, reason: 'đã bỏ qua thì Thêm đưa lại vào chờ');
      expect(await DB.pendingCount(), 1);
      await ins(so('LT0DCTEST00012', '2026-11-30'));
      expect(await DB.addPendingFromScan(s), isFalse);
    });
  });

  test('nâng DB v10 → v11: giữ chuyến và bản check tiền, thêm bảng đối chiếu', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = Directory.systemTemp.createTempSync('stn_v11_');
    await databaseFactory.setDatabasesPath(dir.path);
    final path = p.join(dir.path, 'so_thu_nhap.db');
    final old = await openDatabase(path, version: 10, onCreate: (d, v) async {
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
      await d.execute('CREATE TABLE check_tien_snapshots(id INTEGER PRIMARY KEY AUTOINCREMENT, month TEXT NOT NULL, email TEXT NOT NULL, checked_at TEXT NOT NULL, trips_json TEXT NOT NULL, totals_json TEXT NOT NULL, match_pct REAL, khop INTEGER, lech INTEGER, thieu INTEGER, chua_co INTEGER, so_trip_money INTEGER, cty_phi_dv REAL, cty_tong REAL, so_tong INTEGER)');
    });
    await old.insert('trips', {'date': '2026-11-24', 'route': 'Nội Vùng', 'from_pts': 'A', 'to_pts': 'B', 'price': 450000, 'note': 'LT0KEEP0000001 · 10:00–12:00', 'vehicle': vehicles[0]});
    await old.insert('check_tien_snapshots', {'month': '2026-11', 'email': 'a@b.c', 'checked_at': '2026-11-30T17:00:00', 'trips_json': '[]', 'totals_json': '{}'});
    await old.insert('settings', {'k': 'name', 'v': 'Tài xế'});
    await old.close();

    await DB.init();
    expect(await DB.db.getVersion(), 12);
    expect((await DB.trips()).single.price, 450000);
    expect(await DB.get('name'), 'Tài xế');
    expect(await DB.latestCheckTienSnapshot(month: '2026-11'), isNotNull);
    final names = (await DB.db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'")).map((e) => '${e['name']}').toSet();
    expect(names, containsAll(['spx_scans', 'trip_date_fixes', 'check_tien_snapshots', 'trip_sync_log']));
    expect(await DB.spxScans(), isEmpty);
    await DB.db.close();
    dir.deleteSync(recursive: true);
  });

  testWidgets('trang chủ: thẻ Đối chiếu SPX nằm giữa Check tiền và Chuyến chờ; menu ngay dưới Check tiền', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Home(debugSkipLoad: true, debugSpxEnabled: true, debugPendingCount: 0)));
    await tester.pump();
    final yCheck = tester.getTopLeft(find.byKey(const ValueKey('check-tien-entry'))).dy;
    final yDc = tester.getTopLeft(find.byKey(const ValueKey('doi-chieu-entry'))).dy;
    final yPend = tester.getTopLeft(find.byKey(const ValueKey('spx-pending-entry'))).dy;
    expect(yCheck < yDc && yDc < yPend, isTrue);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    final mCheck = tester.getTopLeft(find.text('💰 Check tiền công ty')).dy;
    final mDc = tester.getTopLeft(find.text('🔀 Đối chiếu SPX')).dy;
    expect(mDc > mCheck, isTrue);
  });

  testWidgets('Đối chiếu SPX và Chuyến chờ mở được khi CHƯA kích hoạt (chỉ Check tiền bị khoá)', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory dir;
    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      dir = Directory.systemTemp.createTempSync('stn_dc_nolock_');
      await databaseFactory.setDatabasesPath(dir.path);
      await DB.init();
    });
    await tester.pumpWidget(const MaterialApp(home: Home(debugSkipLoad: true, debugSpxEnabled: true, debugPendingCount: 1)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('doi-chieu-entry')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    expect(find.byType(DoiChieuPage), findsOneWidget);
    expect(find.textContaining('Mã kích hoạt'), findsNothing);
    expect(find.textContaining('Mã máy'), findsNothing);
    expect(find.text('Đối chiếu SPX'), findsWidgets);
    await tester.pageBack();
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(DoiChieuPage), findsNothing);
    await tester.tap(find.byKey(const ValueKey('spx-pending-entry')));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(PendingTripsPage), findsOneWidget);
    expect(find.textContaining('Mã kích hoạt'), findsNothing);
    await tester.runAsync(() async {
      await DB.db.close();
      dir.deleteSync(recursive: true);
    });
  });

  test('đồng bộ sang native cho thông báo Đối chiếu: mã → ngày sổ, mã → ngày giao', () {
    final pl = doiChieuSyncPayload([
      so('LT0DCTEST00023', '2026-11-29'),
      so('lt0dctest00034', '2026-11-1'),
      so('', '2026-11-21'),
    ], [
      const SpxScan(code: 'LT0DCTEST00023', cardDate: '2026-11-29', doneDate: '2026-11-30'),
      const SpxScan(code: 'LT0DCTEST00034', cardDate: '2026-11-01'),
    ]);
    expect(pl['so'], {'LT0DCTEST00023': '2026-11-29', 'LT0DCTEST00034': '2026-11-01'});
    expect(pl['done'], {'LT0DCTEST00023': '2026-11-30'});
  });

  group('màn Đối chiếu SPX', () {
    testWidgets('chưa quét: hướng dẫn và quy tắc ngày', (t) async {
      await t.pumpWidget(MaterialApp(home: DoiChieuPage(source: _FakeSource([], []), initialMonth: DateTime(2026, 11))));
      await t.pumpAndSettle();
      expect(find.text('Chưa quét chuyến nào tháng 11'), findsOneWidget);
      expect(find.text('Cách quét tab Đã giao hàng'), findsOneWidget);
      expect(find.textContaining('Ngày chuẩn là ngày “Đã giao hàng”'), findsOneWidget);
    });

    testWidgets('có kết quả: tóm tắt, 4 nhóm, Sửa ngày rồi Hoàn tác', (t) async {
      final src = _FakeSource([
        const SpxScan(code: 'LT0DCTEST00023', cardDate: '2026-11-29', doneDate: '2026-11-30', doneTime: '14:40', seenAt: '2026-11-30T17:20:00'),
        const SpxScan(code: 'LT0DCTEST00034', cardDate: '2026-11-01', seenAt: '2026-11-30T17:20:00'),
        const SpxScan(code: 'LT0DCTEST00045', cardDate: '2026-11-15', depPlace: 'BD B Mega SOC', arrPlace: 'D2/Cát Lái', seenAt: '2026-11-30T17:20:00'),
      ], [
        so('LT0DCTEST00023', '2026-11-29', id: 1),
        so('LT0DCTEST00034', '2026-11-01', id: 2),
        so('LT0DCTEST00078', '2026-11-20', id: 3),
      ]);
      await t.binding.setSurfaceSize(const Size(420, 2400));
      await t.pumpWidget(MaterialApp(home: DoiChieuPage(source: src, initialMonth: DateTime(2026, 11))));
      await t.pumpAndSettle();
      expect(find.text('Đã quét 3 chuyến tháng 11, từ 01/11 đến 30/11'), findsOneWidget);
      expect(find.text('1 chuyến khớp với sổ'), findsOneWidget);
      expect(find.text('2 cần xem'), findsOneWidget);
      for (final g in ['Thiếu trong sổ', 'Sai ngày', 'Sổ có, SPX chưa thấy', 'Khớp']) {
        expect(find.text(g), findsOneWidget);
      }
      expect(find.text('Quét lại'), findsOneWidget);
      expect(find.text('Thêm'), findsOneWidget);
      expect(find.text('Đồng bộ theo app tài xế'), findsOneWidget);
      expect(find.byKey(const ValueKey('dc-sync-all')), findsOneWidget);
      expect(find.byKey(const ValueKey('dc-chua-quet-toi')), findsOneWidget);

      await t.tap(find.text('Sửa ngày'));
      await t.pumpAndSettle();
      await t.tap(find.text('SỬA NGÀY'));
      await t.pumpAndSettle();
      expect(src.tt.firstWhere((e) => e.id == 1).date, '2026-11-30');
      expect(find.text('Đã sửa'), findsOneWidget);
      expect(find.text('2 chuyến khớp với sổ'), findsOneWidget);

      await t.tap(find.text('Hoàn tác'));
      await t.pumpAndSettle();
      expect(src.tt.firstWhere((e) => e.id == 1).date, '2026-11-29');
      expect(find.text('Đã sửa'), findsNothing);
      expect(find.text('Sửa ngày'), findsOneWidget);
      await t.binding.setSurfaceSize(null);
    });
  });
}

class _FakeSource extends DoiChieuSource {
  final List<SpxScan> s;
  final List<Trip> tt;
  final List<DateFix> fx = [];
  _FakeSource(this.s, this.tt);
  @override
  Future<List<SpxScan>> scans() async => s;
  @override
  Future<List<Trip>> trips() async => tt;
  @override
  Future<List<DateFix>> fixes() async => fx;
  @override
  Future<int> ingest() async => 0;
  @override
  Future<List<TripSyncLog>> syncs() async => [];
  @override
  Future<DateFix?> fixDate(int tripId, String newDate, String code) async {
    final t = tt.firstWhere((e) => e.id == tripId);
    final f = DateFix(id: fx.length + 1, tripId: tripId, code: code, oldDate: t.date, newDate: newDate);
    t.date = newDate;
    fx.add(f);
    return f;
  }

  @override
  Future<bool> undo(int fixId) async {
    final i = fx.indexWhere((e) => e.id == fixId);
    final f = fx[i];
    tt.firstWhere((e) => e.id == f.tripId).date = f.oldDate;
    fx[i] = DateFix(id: f.id, tripId: f.tripId, code: f.code, oldDate: f.oldDate, newDate: f.newDate, undone: true);
    return true;
  }
}
