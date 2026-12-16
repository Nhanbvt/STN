import 'dart:io';
import 'package:flutter/services.dart';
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
    SpxCapture.instance.debugIsAndroid = null;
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
    expect(await ingestSpxText(listA), 0, reason: 'quét lại không thêm và không báo lần nữa');
    expect(await DB.codesToNotify(['LT1QBM546NEW01']), isEmpty);
    expect(await DB.pendingCount(), 1);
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
    // Thêm chuyến mới trùng mã bị chặn; sổ cũ (nhập trước đây) vẫn có thể có 2 chuyến cùng mã.
    expect(await DB.saveTrip(Trip(date: '2026-11-29', route: 'Nội Thành', vehicle: vehicles[0], from: ['C'], to: ['D'], note: 'LT1SHARE000001 · 12:00–13:00')), isFalse);
    await DB.db.insert('trips', (Trip(date: '2026-11-29', route: 'Nội Thành', vehicle: vehicles[0], from: ['C'], to: ['D'], note: 'LT1SHARE000001 · 12:00–13:00').toMap()..remove('id')));
    expect((await DB.duplicateCodeGroups()).single, hasLength(2));
    await DB.markCodesNotified(['LT1SHARE000001']);
    final ts = await DB.trips();
    expect(ts, hasLength(2));
    expect(await DB.deleteTrip(ts.first.id!), isNull);
    expect(await DB.codeExists('LT1SHARE000001'), isTrue);
    expect(await DB.isCodeNotified('LT1SHARE000001'), isTrue);
    expect(await DB.codesToNotify(['LT1SHARE000001']), isEmpty);
  });


  test('sửa chuyến và ghi chú không gỡ mã, không mất chuyến', () async {
    await DB.saveTrip(Trip(
      date: '2026-11-29',
      route: 'Nội Thành',
      vehicle: vehicles[0],
      from: ['A'],
      to: ['B'],
      note: 'LT1EDIT0000001 · 10:00–12:00',
    ));
    await DB.markCodesNotified(['LT1EDIT0000001']);
    var t = (await DB.trips()).single;
    final id = t.id;
    t.date = '2026-11-30';
    t.note = 'LT1EDIT0000001 · 10:00–13:00';
    t.from = ['A2'];
    t.to = ['B2'];
    t.route = 'Nội Vùng';
    await DB.saveTrip(t);
    final u = (await DB.trips()).single;
    expect(u.id, id);
    expect(await DB.trips(), hasLength(1));
    expect(u.date, '2026-11-30');
    expect(u.note, 'LT1EDIT0000001 · 10:00–13:00');
    expect(u.from, ['A2']);
    expect(u.to, ['B2']);
    expect(u.route, 'Nội Vùng');
    expect(await DB.isCodeNotified('LT1EDIT0000001'), isTrue);
    expect(await DB.codeExists('LT1EDIT0000001'), isTrue);
    expect(await DB.codesToNotify(['LT1EDIT0000001']), isEmpty);

    // Đổi mã trong ghi chú: chuyến vẫn còn, mã cũ không bị quên nhầm; mã mới nằm trong sổ nên không báo.
    u.note = 'LT1EDIT0000002 · 10:00–13:00';
    await DB.saveTrip(u);
    final v = (await DB.trips()).single;
    expect(v.id, id);
    expect(v.note, 'LT1EDIT0000002 · 10:00–13:00');
    expect(await DB.codeExists('LT1EDIT0000002'), isTrue);
    expect(await DB.codeExists('LT1EDIT0000001'), isFalse);
    expect(await DB.isCodeNotified('LT1EDIT0000001'), isTrue);
    expect(await DB.codesToNotify(['LT1EDIT0000002']), isEmpty);
  });

  test('xoá chuyến không có mã SPX không đụng mã khác', () async {
    await DB.saveTrip(Trip(date: '2026-11-30', route: 'Nội Thành', vehicle: vehicles[0], from: ['A'], to: ['B'], note: 'đi hàng thường'));
    await DB.markCodesNotified(['LT1KEEP0000001']);
    await DB.db.insert('pending_trips', {
      'code': 'LT1KEEP0000001',
      'date': '2026-11-30',
      'dep_time': '',
      'dep_place': 'X',
      'arr_time': '',
      'arr_place': 'Y',
      'stations': '2 Trạm',
      'stops': '[]',
      'raw_text': '',
      'captured_at': '',
      'status': 'skipped',
    });
    final trip = (await DB.trips()).single;
    expect(await DB.deleteTrip(trip.id!), isNull);
    expect(await DB.trips(), isEmpty);
    expect(await DB.isCodeNotified('LT1KEEP0000001'), isTrue);
    expect(await DB.pendingByCode('LT1KEEP0000001'), isNotNull);
    expect(await DB.codesToNotify(['LT1KEEP0000001']), isEmpty);
  });

  test('xoá khỏi sổ gọi forgetKnownCodes trên MethodChannel ngay', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final calls = <MethodCall>[];
    const ch = MethodChannel('com.trungnhan.so_thu_nhap/spx');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null);
      SpxCapture.instance.debugIsAndroid = null;
    });
    SpxCapture.instance.debugIsAndroid = true;

    await DB.saveTrip(Trip(date: '2026-11-30', route: 'Nội Thành', vehicle: vehicles[0], from: ['A'], to: ['B'], note: 'LT1QBM546NEW01 · 20:00–21:00'));
    await DB.markCodesNotified(['LT1QBM546NEW01']);
    await DB.db.insert('pending_trips', {
      'code': 'LT1QBM546NEW01',
      'date': '2026-11-30',
      'dep_time': '20:00',
      'dep_place': 'A',
      'arr_time': '21:00',
      'arr_place': 'B',
      'stations': '2 Trạm',
      'stops': '[]',
      'raw_text': '',
      'captured_at': '',
      'status': 'saved',
    });
    final trip = (await DB.trips()).single;
    expect(await deleteTripAndForget(trip.id!), 'LT1QBM546NEW01');
    expect(await DB.pendingByCode('LT1QBM546NEW01'), isNull);
    expect(await DB.isCodeNotified('LT1QBM546NEW01'), isFalse);
    final forget = calls.where((c) => c.method == 'forgetKnownCodes').toList();
    expect(forget, hasLength(1));
    expect(forget.single.arguments, ['LT1QBM546NEW01']);
  });

  test('mã sổ LT0QBU5481LE3 không làm nuốt thẻ Cần giao LT0QBU5481RL1', () async {
    await DB.saveTrip(Trip(
      date: '2026-11-30',
      route: 'Nội Thành',
      vehicle: vehicles[0],
      from: ['BD B Mega SOC'],
      to: ['D2/Cát Lái'],
      note: 'LT0QBU5481LE3 · 10:00–12:00',
    ));
    // Cùng tiền tố LT0QBU5481 nhưng mã khác — so khớp phải là đúng nguyên mã, không dùng startsWith/contains.
    expect('LT0QBU5481RL1'.startsWith('LT0QBU5481'), isTrue);
    expect(await DB.codeExists('LT0QBU5481LE3'), isTrue);
    expect(await DB.codeExists('LT0QBU5481RL1'), isFalse);
    expect(await DB.isCodeKnown('LT0QBU5481RL1'), isFalse);
    expect(await DB.codesToNotify(['LT0QBU5481RL1', 'LT0QBU5481LE3']), ['LT0QBU5481RL1']);

    const canGiao = '''
Cần giao (1)
2026-11-30
LT0QBU5481RL1
14:00 50-HCM D2 Hub → 18:20 BD B Mega SOC
2 Trạm
''';
    expect(await ingestSpxText(canGiao), 1);
    final p = (await DB.pendingTrips()).single;
    expect(p.code, 'LT0QBU5481RL1');
    expect(p.depPlace, '50-HCM D2 Hub');
    expect(p.arrPlace, 'BD B Mega SOC');
    expect(p.depTime, '14:00');
    expect(p.arrTime, '18:20');
    expect(await DB.codesToNotify(['LT0QBU5481RL1']), isEmpty, reason: 'vừa vào chờ thì không báo lại');
  });

  test('SpxCapture no-op khi không phải Android (iOS)', () async {
    SpxCapture.instance.debugIsAndroid = false;
    await SpxCapture.instance.start();
    expect(await SpxCapture.instance.isEnabled(), isFalse);
    expect(await SpxCapture.instance.takeQueue(), isEmpty);
    expect(await SpxCapture.instance.detectedPackage(), isNull);
    await SpxCapture.instance.syncKnownCodes(['LT1IOS00000001']);
    await SpxCapture.instance.forgetKnownCodes(['LT1IOS00000001']);
    await SpxCapture.instance.openAccessibilitySettings();
    await SpxCapture.instance.openAppInfo();
  });

  test('iOS: Phím tắt gửi chữ vào hàng chờ native, ingest đọc và thêm chuyến chờ', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final calls = <MethodCall>[];
    final now = DateTime.now();
    final ymd = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final ocr = listA.replaceAll('2026-11-30', ymd).replaceAll('LT1QBM546NEW01', 'LT1IOSSHORT001');
    const ch = MethodChannel('com.trungnhan.so_thu_nhap/spx');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      calls.add(call);
      if (call.method == 'takeQueue') {
        return [
          {'text': ocr, 'lastCode': '', 'package': 'ios.shortcut', 'label': 'Phím tắt iOS'}
        ];
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null);
      SpxCapture.instance.debugIsIOS = null;
    });
    SpxCapture.instance.debugIsIOS = true;
    expect(SpxCapture.instance.isAndroid, isFalse);
    expect(await ingestSpxCaptures(), 1);
    expect((await DB.pendingTrips()).single.code, 'LT1IOSSHORT001');
    expect(calls.where((c) => c.method == 'syncKnownCodes'), isEmpty, reason: 'iOS không có service để đồng bộ mã');
  });
}
