import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'spx_parser.dart';
import 'db.dart';
import 'doi_chieu.dart';
import 'spx_ocr.dart';

const _ch = MethodChannel('com.trungnhan.so_thu_nhap/spx');
const _ev = EventChannel('com.trungnhan.so_thu_nhap/spx_events');

/// Cầu nối tới AccessibilityService trên Android. iOS/khác: no-op.
class SpxCapture {
  SpxCapture();
  static SpxCapture instance = SpxCapture();

  /// Chỉ dùng trong test để giả lập Android và kiểm tra MethodChannel.
  bool? debugIsAndroid;

  bool get isAndroid {
    if (debugIsAndroid != null) return debugIsAndroid!;
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  /// Chỉ dùng trong test để giả lập iOS.
  bool? debugIsIOS;

  /// iOS: chữ đến từ Phím tắt (stn://spx?text=...), native giữ hàng chờ cùng kênh với Android.
  bool get isIOS {
    if (debugIsIOS != null) return debugIsIOS!;
    if (debugIsAndroid != null) return false;
    try {
      return Platform.isIOS;
    } catch (_) {
      return false;
    }
  }

  /// Nền tảng có hàng chờ chữ SPX (Android: AccessibilityService, iOS: Phím tắt).
  bool get hasQueue => isAndroid || isIOS;

  StreamSubscription? _sub;
  final _ctrl = StreamController<String>.broadcast();
  Stream<String> get events => _ctrl.stream;

  Future<void> start() async {
    if (!hasQueue) return;
    _sub ??= _ev.receiveBroadcastStream().listen((e) {
      final name = e is Map ? '${e['type'] ?? e}' : '$e';
      _ctrl.add(name);
    }, onError: (_) {});
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
  }

  Future<bool> isEnabled() async {
    if (!isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('isEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openAccessibilitySettings() async {
    if (!isAndroid) return;
    try {
      await _ch.invokeMethod('openAccessibilitySettings');
    } catch (_) {}
  }

  Future<void> openAppInfo() async {
    if (!isAndroid) return;
    try {
      await _ch.invokeMethod('openAppInfo');
    } catch (_) {}
  }

  Future<String?> detectedPackage() async {
    if (!isAndroid) return null;
    try {
      return await _ch.invokeMethod<String>('detectedPackage');
    } catch (_) {
      return null;
    }
  }

  Future<String?> detectedLabel() async {
    if (!isAndroid) return null;
    try {
      return await _ch.invokeMethod<String>('detectedLabel');
    } catch (_) {
      return null;
    }
  }

  Future<void> resetDetectedPackage() async {
    if (!isAndroid) return;
    try {
      await _ch.invokeMethod('resetDetectedPackage');
    } catch (_) {}
  }

  /// Hàng chờ chữ đã lấy: {text, lastCode, package, label}.
  Future<List<Map<String, String>>> takeQueue() async {
    if (!hasQueue) return const [];
    try {
      final raw = await _ch.invokeMethod('takeQueue');
      if (raw is! List) return const [];
      return [
        for (final e in raw)
          if (e is Map)
            {for (final k in e.keys) '$k': '${e[k] ?? ''}'}
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<String?> consumeLaunchAction() async {
    if (!hasQueue) return null;
    try {
      return await _ch.invokeMethod<String>('consumeLaunchAction');
    } catch (_) {
      return null;
    }
  }

  /// Đồng bộ danh sách mã đã biết sang native để service không báo lại (thêm vào tập hiện có).
  Future<void> syncKnownCodes([List<String>? codes]) async {
    if (!isAndroid) return;
    try {
      final all = codes ?? await DB.allKnownTripCodes();
      await _ch.invokeMethod('syncKnownCodes', all);
    } catch (_) {}
  }

  /// Gửi sang native: mã → ngày trong sổ, mã → ngày "Đã giao hàng" đã biết,
  /// để thông báo Đối chiếu khi đang cuộn tab Đã giao hàng tính đúng số cần xem.
  /// [from]: ngày đầu kỳ đang xem (yyyy-MM-dd), để thông báo quét báo "Đủ rồi" khi cuộn tới.
  Future<void> syncDoiChieu({String? from}) async {
    if (!isAndroid) return;
    try {
      final trips = await DB.trips();
      await _ch.invokeMethod('syncDoiChieu', <String, Object>{
        ...doiChieuSyncPayload(trips, await DB.spxScans()),
        'soDays': soDayCounts(trips),
        if (from != null && from.isNotEmpty) 'from': from,
      });
    } catch (_) {}
  }

  /// Gỡ mã khỏi tập native ngay, để lần quét SPX tiếp theo báo lại. Dùng sau khi xoá chuyến khỏi sổ.
  Future<void> forgetKnownCodes(Iterable<String> codes) async {
    if (!isAndroid) return;
    final list = [for (final c in codes) c.trim().toUpperCase()].where((c) => c.isNotEmpty).toList();
    if (list.isEmpty) return;
    try {
      await _ch.invokeMethod('forgetKnownCodes', list);
    } catch (_) {}
  }
}

/// Dữ liệu đồng bộ cho thông báo Đối chiếu phía native.
Map<String, Map<String, String>> doiChieuSyncPayload(List<Trip> trips, List<SpxScan> scans) {
  final so = <String, String>{};
  for (final t in trips) {
    final c = tripCodeOf(t.note);
    if (c != null) so[c.toUpperCase()] = normYmd(t.date);
  }
  return {
    'so': so,
    'done': {for (final s in scans) if (s.confirmed) s.code.toUpperCase(): s.doneDate!},
  };
}

/// Xoá chuyến khỏi sổ rồi gỡ mã trên native ngay (no-op nếu không phải Android).
Future<String?> deleteTripAndForget(int id) async {
  final code = await DB.deleteTrip(id);
  if (code != null) {
    try { await SpxCapture.instance.forgetKnownCodes([code]); } catch (_) {}
  }
  return code;
}

/// Đọc hàng chờ, phân tích, ghi bảng chuyến chờ. Trả về số chuyến mới.
/// iOS: lần ingest gần nhất có màn tab Đã giao hàng không (để mở Đối chiếu thay vì Chuyến chờ).
bool lastSpxDelivered = false;

Future<int> ingestSpxCaptures({String? Function()? lastCodeFallback}) async {
  final items = await SpxCapture.instance.takeQueue();
  var added = 0;
  String? remembered;
  if (items.isNotEmpty) lastSpxDelivered = false;
  final fromIos = items.any((e) => e['package'] == 'ios.shortcut');
  if (fromIos) {
    try { await DB.healOcrCodes(); } catch (_) {}
  }
  for (final item in items) {
    var text = item['text'] ?? '';
    // iOS: STN tự đọc ảnh (Vision), dựng lại chữ theo cột như Android.
    final boxes = item['boxes'] ?? '';
    if (boxes.trim().isNotEmpty) {
      text = layoutOcr(parseOcrBoxes(boxes));
    } else if (item['package'] == 'ios.shortcut') {
      text = normalizeOcrText(text);
    }
    final ocr = item['package'] == 'ios.shortcut';
    if (ocr) {
      // Vision hay đọc O thành 0: đưa mã về mã đã có trong sổ / chuyến chờ / thẻ đã quét.
      try {
        final book = [for (final t in await DB.trips()) if (tripCodeOf(t.note) != null) tripCodeOf(t.note)!];
        final pend = [for (final p in await DB.pendingTrips()) p.code];
        final scans = [for (final x in await DB.spxScans()) x.code];
        text = canonicalizeOcrCodes(text, [book, pend, scans]);
      } catch (_) {}
    }
    if (ocr && spxLooksDelivered(text)) lastSpxDelivered = true;
    if (text.trim().isEmpty) continue;
    final lastCode = (item['lastCode'] ?? '').trim().isEmpty ? remembered : item['lastCode']!.trim();
    if (isMissionDetail(text)) {
      added += await ingestSpxText(text, lastCode: tripCodeOf(text) ?? lastCode);
      continue;
    }
    final n = await ingestSpxText(text, freshStops: ocr);
    added += n;
    remembered = tripCodeOf(text) ?? remembered;
  }
  try { await SpxCapture.instance.syncKnownCodes(); } catch (_) {}
  return added;
}


/// Thẻ có ngày trước mốc này (hôm nay − 2 ngày) là chuyến đã giao cũ: không tự thêm vào Chuyến chờ.
String autoPendingCutoff(DateTime now) {
  final d = DateTime(now.year, now.month, now.day - 2);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

Future<int> ingestSpxText(String text, {String? lastCode, DateTime Function()? clock, bool freshStops = false}) async {
  if (text.trim().isEmpty) return 0;
  if (isMissionDetail(text)) {
    final d = parseSpxMissionDetail(text);
    if (d != null) {
      await DB.upgradePendingFromDetail(d, code: lastCode);
      // Đối chiếu SPX: gắn ngày "Đã giao hàng" vào thẻ đã quét; chuyến chờ cùng mã lấy ngày hoàn thành.
      try {
        final code = await DB.applyDetailToScans(d, lastCode: lastCode);
        final p = code == null ? null : await DB.pendingByCode(code);
        if (p != null && p.id != null && p.status == 'pending' && d.deliveredDate != null && p.date != d.deliveredDate) {
          await DB.updatePending(p.copyWith(date: d.deliveredDate));
        }
      } catch (_) {}
    }
    return 0;
  }
  var added = 0;
  final codes = <String>[];
  final now = clock?.call() ?? DateTime.now();
  final seenAt = now.toIso8601String();
  final cutoff = autoPendingCutoff(now);
  final parsed = parseSpxScreen(text, now: now);
  // Màn có thẻ cũ = tab Đã giao hàng: thẻ bị cắt mép (không thấy ngày) trên màn này cũng coi là cũ.
  final screenOld = parsed.any((t) => !t.dateGuessed && t.date.compareTo(cutoff) < 0);
  for (final t in parsed) {
    codes.add(t.code);
    SpxScan? stored;
    try { stored = await DB.spxScan(t.code); } catch (_) {}
    try { await DB.upsertSpxScan(SpxScan.fromParsed(t, seenAt: seenAt), freshStops: freshStops); } catch (_) {}
    // Thẻ cũ (tab Đã giao hàng) chỉ để Đối chiếu, không tự vào Chuyến chờ; thiếu thì anh bấm Thêm ở Đối chiếu.
    if (!t.dateGuessed && t.date.compareTo(cutoff) < 0) continue;
    if (t.dateGuessed && (screenOld || (stored != null && stored.cardDate.isNotEmpty && stored.cardDate.compareTo(cutoff) < 0))) continue;
    if (freshStops && await DB.revivePendingTrip(t)) {
      added++;
      continue;
    }
    if (await DB.addPendingTrip(t)) added++;
  }
  if (codes.isNotEmpty) {
    await DB.markCodesNotified(codes);
    await SpxCapture.instance.syncKnownCodes();
  }
  return added;
}
