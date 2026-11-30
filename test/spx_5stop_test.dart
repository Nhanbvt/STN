import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:so_thu_nhap/db.dart';
import 'package:so_thu_nhap/spx_capture.dart';
import 'package:so_thu_nhap/spx_parser.dart';
import 'package:so_thu_nhap/spx_pending.dart';

const fiveFull = '''
Line Haul
Chuyến xe
2026-11-30
LT1QBM546ABC1
20:00
21:13
22:00
22:30
23:10
51-HCM Go Vap/Pham …
51-HCM Go Vap/Phuon…
51-HCM D12/Nguyen Van Qua Hub
50-HCM Thu Duc/Linh Trung Hub
HCM Mega SOC
5 Trạm
''';

const fivePartial = '''
Line Haul
Chuyến xe
2026-11-30
LT1QBM546ABC1
20:00
21:13
22:00
51-HCM Go Vap/Pham …
51-HCM Go Vap/Phuon…
51-HCM D12/Nguyen Van Qua Hub
5 Trạm
''';

const fiveDetail = '''
Thông tin nhiệm vụ
1 51-HCM Go Vap/Pham Van Chieu Hub
2 51-HCM Go Vap/Phuong 15 Hub
3 51-HCM D12/Nguyen Van Qua Hub
4 50-HCM Thu Duc/Linh Trung Hub
5 HCM Mega SOC
''';

const fourFull = '''
Line Haul
Chuyến xe
2026-11-30
LT1QBM546FOUR1
19:00
20:10
21:20
22:40
51-HCM Go Vap/Pham Van Chi Hub
51-HCM D12/Nguyen Van Qua Hub
50-HCM Thu Duc/Linh Trung Hub
HCM Mega SOC
4 Trạm
''';

PendingTrip pendingOf(SpxParsedTrip t, {int id = 1}) => PendingTrip(
      id: id,
      code: t.code,
      date: t.date,
      depTime: t.depTime,
      depPlace: t.depPlace,
      arrTime: t.arrTime,
      arrPlace: t.arrPlace,
      stations: t.stations,
      stops: t.stops,
    );

void main() {
  test('5 trạm đầy đủ', () {
    final r = parseSpxScreen(fiveFull, now: DateTime(2026, 11, 30));
    expect(r, hasLength(1));
    final t = r.single;
    expect(t.code, 'LT1QBM546ABC1');
    expect(t.stops.length, 5);
    expect(t.isIncomplete, isFalse);
    expect(t.missingCount, 0);
    expect(t.ghepCount, 3);
    expect(t.arrPlace, 'HCM Mega SOC');
    expect(t.arrTime, '23:10');
    expect(t.routeText, contains('→'));
    expect(t.stations, '5 Trạm');
  });

  test('4 trạm đầy đủ', () {
    final r = parseSpxScreen(fourFull, now: DateTime(2026, 11, 30));
    expect(r, hasLength(1));
    final t = r.single;
    expect(t.stops.length, 4);
    expect(t.isIncomplete, isFalse);
    expect(t.ghepCount, 2);
    expect(t.arrPlace, 'HCM Mega SOC');
    expect(t.arrTime, '22:40');
    expect(t.depTime, '19:00');
  });

  test('5 trạm chỉ thấy 3 vẫn giữ chuyến và đánh dấu còn thiếu', () {
    final r = parseSpxScreen(fivePartial, now: DateTime(2026, 11, 30));
    expect(r, isNotEmpty, reason: 'không được bỏ chuyến khi thẻ bị cắt');
    final t = r.single;
    expect(t.stops.length, 3);
    expect(t.stations, '5 Trạm');
    expect(t.isIncomplete, isTrue);
    expect(t.missingCount, 2);
    expect(t.ghepCount, 3);
    expect(t.depPlace, startsWith('51-HCM Go Vap/Pham'));
    expect(t.arrPlace, isEmpty, reason: 'trạm cuối đang thấy chưa phải nơi đến');
    expect(t.arrTime, isEmpty);
    expect(t.stops.last.name, contains('Nguyen Van Qua'));
    expect(t.stops.last.time, '22:00');
    expect(formatSpxNote(t.code, t.stops, stations: t.stations), 'LT1QBM546ABC1 · 20:00–');
  });

  test('nâng từ màn chi tiết: đủ 5 điểm, giờ thiếu để trống, đích là trạm cuối', () {
    final partial = parseSpxScreen(fivePartial, now: DateTime(2026, 11, 30)).single;
    final detail = parseSpxMissionDetail(fiveDetail);
    expect(detail, isNotNull);
    expect(detail!.names, hasLength(5));
    expect(pendingMatchesDetail(partial.stops, detail.names), isTrue);
    final merged = mergeStopsWithDetail(partial.stops, detail.names);
    expect(merged, hasLength(5));
    expect(merged[0].name, '51-HCM Go Vap/Pham Van Chieu Hub');
    expect(merged[0].time, '20:00');
    expect(merged[1].name, '51-HCM Go Vap/Phuong 15 Hub');
    expect(merged[1].time, '21:13');
    expect(merged[2].name, '51-HCM D12/Nguyen Van Qua Hub');
    expect(merged[2].time, '22:00');
    expect(merged[3].name, '50-HCM Thu Duc/Linh Trung Hub');
    expect(merged[3].time, isEmpty);
    expect(merged[4].name, 'HCM Mega SOC');
    expect(merged[4].time, isEmpty);
    final trip = SpxParsedTrip(code: partial.code, date: partial.date, stops: merged, stations: '5 Trạm');
    expect(trip.isIncomplete, isFalse);
    expect(trip.arrPlace, 'HCM Mega SOC');
    expect(trip.arrTime, isEmpty);
    expect(formatSpxNote(trip.code, trip.stops), 'LT1QBM546ABC1 · 20:00–');
  });

  group('cơ sở dữ liệu', () {
    late Directory dir;
    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      dir = Directory.systemTemp.createTempSync('stn_5stop_');
      await databaseFactory.setDatabasesPath(dir.path);
      await DB.init();
    });
    tearDown(() async {
      await DB.db.close();
      dir.deleteSync(recursive: true);
    });

    test('thêm chuyến thiếu điểm rồi nâng đủ từ màn chi tiết', () async {
      expect(await ingestSpxText(fivePartial), 1);
      var p = (await DB.pendingTrips()).single;
      expect(p.code, 'LT1QBM546ABC1');
      expect(p.stops, hasLength(3));
      expect(p.isIncomplete, isTrue);
      expect(p.missingCount, 2);
      expect(p.arrPlace, isEmpty);
      expect(p.arrTime, isEmpty);

      await ingestSpxText(fiveDetail, lastCode: 'LT1QBM546ABC1');
      p = (await DB.pendingTrips()).single;
      expect(p.stops, hasLength(5));
      expect(p.isIncomplete, isFalse);
      expect(p.stops.last.name, 'HCM Mega SOC');
      expect(p.arrPlace, 'HCM Mega SOC');
      expect(p.arrTime, isEmpty);
      expect(p.stops[3].time, isEmpty);
      expect(p.toPoints.first, 'HCM Mega SOC');
    });
  });

  testWidgets('thẻ chờ 5 tên dài xuống dòng, giữ huy hiệu Ghép, hiện cảnh báo thiếu điểm', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final partial = parseSpxScreen(fivePartial, now: DateTime(2026, 11, 30)).single;
    final fullNames = const [
      '51-HCM Go Vap/Pham Van Chieu Hub',
      '51-HCM Go Vap/Phuong 15 Hub',
      '51-HCM D12/Nguyen Van Qua Hub',
      '50-HCM Thu Duc/Linh Trung Hub',
      'HCM Mega SOC',
    ];
    final full = PendingTrip(
      id: 2,
      code: 'LT1QBM546FIVE1',
      date: '2026-11-30',
      depTime: '20:00',
      depPlace: fullNames.first,
      arrTime: '23:10',
      arrPlace: fullNames.last,
      stations: '5 Trạm',
      stops: [
        const SpxStop(time: '20:00', name: '51-HCM Go Vap/Pham Van Chieu Hub'),
        const SpxStop(time: '21:13', name: '51-HCM Go Vap/Phuong 15 Hub'),
        const SpxStop(time: '22:00', name: '51-HCM D12/Nguyen Van Qua Hub'),
        const SpxStop(time: '22:30', name: '50-HCM Thu Duc/Linh Trung Hub'),
        const SpxStop(time: '23:10', name: 'HCM Mega SOC'),
      ],
    );

    await tester.pumpWidget(MaterialApp(
      home: PendingTripsPage(initialItems: [pendingOf(partial), full], initialBands: const []),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Ghép 3 điểm'), findsNWidgets(2));
    expect(find.text('Còn thiếu 2 điểm, mở chi tiết chuyến trong SPX để lấy đủ'), findsOneWidget);
    expect(find.textContaining('51-HCM D12/Nguyen Van Qua Hub'), findsWidgets);
    expect(find.textContaining('50-HCM Thu Duc/Linh Trung Hub'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
