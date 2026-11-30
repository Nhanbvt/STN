import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/spx_capture.dart';
import 'package:so_thu_nhap/spx_parser.dart';

const listScreen = '''
Line Haul
Chuyến xe
2026-11-22
LT1QBM546LEW1
20:00
21:13
22:56
51-HCM Go Vap/Pham …
51-HCM Go Vap/Phuon…
HCM Mega SOC
3 Trạm
''';

const detailScreen = '''
Thông tin nhiệm vụ
Đã giao hàng
22:19
22-11-2026
1
51-HCM Go Vap/Pham Van Chieu …
2
51-HCM Go Vap/Phuong 5 Hub
3
HCM Mega SOC
''';

DateTime _clock() => DateTime(2026, 11, 22, 12);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory dir;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('stn_pend_');
    await databaseFactory.setDatabasesPath(dir.path);
    await DB.init();
  });
  tearDown(() async {
    await DB.db.close();
    dir.deleteSync(recursive: true);
  });

  test('thêm chuyến 3 trạm, nâng tên từ màn chi tiết, lưu ghi chú kèm giờ, điểm ghép', () async {
    expect(await ingestSpxText(listScreen, clock: _clock), 1);
    var p = (await DB.pendingTrips()).single;
    expect(p.code, 'LT1QBM546LEW1');
    expect(p.date, '2026-11-22');
    expect(p.ghepCount, 1);
    expect(p.stops[1].name, '51-HCM Go Vap/Phuon…');

    await ingestSpxText(detailScreen, lastCode: 'LT1QBM546LEW1');
    p = (await DB.pendingTrips()).single;
    expect(p.stops[0].name, '51-HCM Go Vap/Pham Van Chieu …');
    expect(p.stops[1].name, '51-HCM Go Vap/Phuong 5 Hub');
    expect(p.stops[2].name, 'HCM Mega SOC');
    expect(p.stops[0].time, '20:00');

    final note = formatSpxNote(p.code, p.stops);
    expect(note, 'LT1QBM546LEW1 · 20:00–22:56');
    expect(p.fromPoints, ['51-HCM Go Vap/Pham Van Chieu …']);
    expect(p.toPoints.first, 'HCM Mega SOC');
    expect(p.toPoints, ['HCM Mega SOC', '51-HCM Go Vap/Phuong 5 Hub']);

    final bands = await DB.bands();
    final band = bands.firstWhere((b) => b.vehicle == vehicles[0] && b.route == 'Nội Thành');
    await DB.saveTrip(Trip(date: p.date, route: 'Nội Thành', vehicle: vehicles[0], from: p.fromPoints, to: p.toPoints, bandId: band.id, note: note));
    await DB.markPendingSaved(p.id!);
    expect(await DB.pendingCount(), 0);
    final t = (await DB.trips()).first;
    expect(t.note, note);
    expect(t.from, p.fromPoints);
    expect(t.to, p.toPoints);
    expect(await DB.codeExists('LT1QBM546LEW1'), isTrue);
    expect(await DB.codeExists(note), isTrue);
    expect(await ingestSpxText(listScreen, clock: _clock), 0); // đã có trong sổ
  });

  test('cuộn tab Đã giao hàng: thẻ cũ (kể cả thẻ cắt mép) không vào Chuyến chờ, không nhân đôi sổ; chỉ lưu để Đối chiếu', () async {
    const delivered = 'Cần giao (0)\nĐã giao hàng (3)\n'
        'LT0DCTEST00111\n09:00\nGV Hub\n11:00\nBD A Mega SOC\n2 Trạm\n' // thẻ trên cùng bị cắt mép
        '2026-11-20\nLT0DCTEST00222\n10:00\nBD B Mega SOC\n12:00\nHCM D12 Hub\n2 Trạm\n'
        '2026-11-19\nLT0DCTEST00333\n13:00\nBD B Mega SOC\n15:00\nHCM D2 Hub\n2 Trạm\n';
    await DB.saveTrip(Trip(date: '2026-11-19', route: 'Nội Thành', vehicle: vehicles[0], from: ['BD B'], to: ['D2'], note: 'LT0DCTEST00333 · 13:00–15:00'));
    DateTime now() => DateTime(2026, 11, 30, 19);
    expect(await ingestSpxText(delivered, clock: now), 0);
    expect(await ingestSpxText(delivered, clock: now), 0);
    expect(await DB.db.query('pending_trips'), isEmpty);
    expect(await DB.trips(), hasLength(1));
    expect((await DB.spxScans()).map((e) => e.code), containsAll(['LT0DCTEST00111', 'LT0DCTEST00222', 'LT0DCTEST00333']));
    expect((await DB.spxScan('LT0DCTEST00111'))!.cardDate, '', reason: 'không đoán ngày hôm nay');
    // Lần sau thấy đủ ngày thì cập nhật; thấy cắt mép lần nữa không đè ngày thật.
    await ingestSpxText('Đã giao hàng (3)\n2026-11-21\nLT0DCTEST00111\n09:00\nGV Hub\n11:00\nBD A Mega SOC\n2 Trạm\n', clock: now);
    await ingestSpxText(delivered, clock: now);
    expect((await DB.spxScan('LT0DCTEST00111'))!.cardDate, '2026-11-21');
    // Thêm (Đối chiếu) từ chối mã đã có trong sổ; chuyến mới trùng mã không lưu được.
    expect(await DB.addPendingFromScan((await DB.spxScan('LT0DCTEST00333'))!), isFalse);
    expect(await DB.saveTrip(Trip(date: '2026-11-19', route: 'Nội Thành', vehicle: vehicles[0], from: ['X'], to: ['Y'], note: 'lt0dctest00333')), isFalse);
    expect(await DB.trips(), hasLength(1));
    // Chuyến hôm nay (tab Cần giao) vẫn vào Chuyến chờ như cũ.
    expect(await ingestSpxText('Cần giao (1)\n2026-11-30\nLT0DCTEST00444\n14:00\nGV Hub\n18:20\nBD B Mega SOC\n2 Trạm\n', clock: now), 1);
  });

  test('trùng mã trong bảng chờ thì không thêm lần nữa', () async {
    expect(await ingestSpxText(listScreen, clock: _clock), 1);
    expect(await ingestSpxText(listScreen, clock: _clock), 0);
    expect(await DB.pendingCount(), 1);
  });

  test('bỏ qua rồi không thêm lại; codeExists vẫn nhận ghi chú kèm giờ', () async {
    expect(await ingestSpxText(listScreen, clock: _clock), 1);
    final p = (await DB.pendingTrips()).single;
    await DB.skipPending(p.id!);
    expect(await DB.pendingCount(), 0);
    expect(await ingestSpxText(listScreen, clock: _clock), 0);
  });
}
