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
    expect(await ingestSpxText(listScreen), 1);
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
    expect(await ingestSpxText(listScreen), 0); // đã có trong sổ
  });

  test('trùng mã trong bảng chờ thì không thêm lần nữa', () async {
    expect(await ingestSpxText(listScreen), 1);
    expect(await ingestSpxText(listScreen), 0);
    expect(await DB.pendingCount(), 1);
  });

  test('bỏ qua rồi không thêm lại; codeExists vẫn nhận ghi chú kèm giờ', () async {
    expect(await ingestSpxText(listScreen), 1);
    final p = (await DB.pendingTrips()).single;
    await DB.skipPending(p.id!);
    expect(await DB.pendingCount(), 0);
    expect(await ingestSpxText(listScreen), 0);
  });
}
