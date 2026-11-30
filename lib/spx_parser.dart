/// Phân tích chữ trên màn Line Haul / Thông tin nhiệm vụ của app SPX Tài xế.
library;

final tripCodeRe = RegExp(r'LT[0-9][0-9A-Z]{10,}', caseSensitive: false);
final dateYmdRe = RegExp(r'\b(\d{4})[/-](\d{1,2})[/-](\d{1,2})\b');
final dateDmyRe = RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})\b');
final timeRe = RegExp(r'\b([01]?\d|2[0-3]):([0-5]\d)\b');
final stationsRe = RegExp(r'(\d+)\s*Trạm', caseSensitive: false);
final ellipsisRe = RegExp(r'[.…]+$');

const _noise = {
  'line haul',
  'chuyến xe',
  'mã tiếp nhận',
  'thông tin nhiệm vụ',
  'đã giao hàng',
  'cần giao',
  'sổ thu nhập',
};

class SpxStop {
  final String time, name;
  const SpxStop({this.time = '', this.name = ''});
  SpxStop copyWith({String? time, String? name}) => SpxStop(time: time ?? this.time, name: name ?? this.name);
  Map<String, String> toJson() => {'time': time, 'name': name};
  static SpxStop fromJson(Map m) => SpxStop(time: '${m['time'] ?? ''}', name: '${m['name'] ?? ''}');
  @override
  String toString() => '$time $name'.trim();
}

class SpxParsedTrip {
  final String code, date, stations, rawText;
  final List<SpxStop> stops;
  /// Thẻ không có ngày trên màn (bị cắt ở mép): [date] là ngày hôm nay đoán tạm.
  final bool dateGuessed;
  const SpxParsedTrip({required this.code, required this.date, required this.stops, this.stations = '', this.rawText = '', this.dateGuessed = false});

  String get depTime => stops.isEmpty ? '' : stops.first.time;
  String get depPlace => stops.isEmpty ? '' : stops.first.name;
  int get expectedStations => expectedStationCount(stations, namedStopCount(stops));
  int get missingCount => missingStopCount(stops, stations);
  bool get isIncomplete => missingCount > 0;
  String get arrTime => isIncomplete || stops.length < 2 ? (isIncomplete ? '' : depTime) : stops.last.time;
  String get arrPlace => isIncomplete || stops.length < 2 ? (isIncomplete ? '' : depPlace) : stops.last.name;
  List<SpxStop> get middle => isIncomplete || stops.length <= 2 ? const [] : stops.sublist(1, stops.length - 1);
  int get ghepCount => ghepStopCount(stops, stations);
  String get routeText => stops.map((s) => s.name).where((n) => n.trim().isNotEmpty).join(' → ');
}

class SpxMissionDetail {
  final List<String> names;
  final String? deliveredTime, deliveredDate, rawText;
  const SpxMissionDetail({required this.names, this.deliveredTime, this.deliveredDate, this.rawText});
}

String? tripCodeOf(String text) => tripCodeRe.firstMatch(text)?.group(0)?.toUpperCase();

String formatSpxNote(String code, List<SpxStop> stops, {String stations = ''}) {
  if (stops.isEmpty) return code;
  final dep = stops.first.time.trim();
  if (stops.length == 1) return dep.isEmpty ? code : '$code · $dep';
  final arr = isIncompleteStops(stops, stations) ? '' : stops.last.time.trim();
  if (dep.isEmpty && arr.isEmpty) return code;
  if (arr.isEmpty) return dep.isEmpty ? code : '$code · $dep–';
  if (dep.isEmpty) return '$code · –$arr';
  return '$code · $dep–$arr';
}

int namedStopCount(List<SpxStop> stops) => stops.where((s) => s.name.trim().isNotEmpty).length;

int expectedStationCount(String stations, [int fallback = 0]) {
  final n = int.tryParse(stationsRe.firstMatch(stations)?.group(1) ?? '');
  return (n != null && n > 0) ? n : fallback;
}

int missingStopCount(List<SpxStop> stops, String stations) {
  final named = namedStopCount(stops);
  return (expectedStationCount(stations, named) - named).clamp(0, 99);
}

bool isIncompleteStops(List<SpxStop> stops, String stations) => missingStopCount(stops, stations) > 0;

int ghepStopCount(List<SpxStop> stops, String stations) =>
    (expectedStationCount(stations, namedStopCount(stops)) - 2).clamp(0, 99);

/// Khớp từng điểm đang thấy với danh sách chi tiết theo tiền tố, không yêu cầu cùng số lượng.
bool pendingMatchesDetail(List<SpxStop> stops, List<String> names) {
  var j = 0;
  var any = false;
  for (final s in stops) {
    final a = stripEllipsis(s.name).toLowerCase();
    if (a.isEmpty) continue;
    var found = false;
    for (var i = j; i < names.length; i++) {
      final b = stripEllipsis(names[i]).toLowerCase();
      if (b.isEmpty) continue;
      if (b.startsWith(a) || a.startsWith(b)) {
        found = true;
        any = true;
        j = i + 1;
        break;
      }
    }
    if (!found) return false;
  }
  return any;
}

String stripEllipsis(String s) => s.trim().replaceAll(ellipsisRe, '').trimRight();

bool isTruncated(String s) {
  final t = s.trim();
  return t.endsWith('…') || t.endsWith('...');
}

/// Chọn tên đầy đủ hơn khi bản danh sách bị cắt ("51-HCM Go Vap/Pham …").
String upgradePlaceName(String oldName, String newName) {
  final o = oldName.trim(), n = newName.trim();
  if (n.isEmpty) return o;
  if (o.isEmpty) return n;
  final os = stripEllipsis(o), ns = stripEllipsis(n);
  if (os.isEmpty) return n;
  if (ns.toLowerCase().startsWith(os.toLowerCase()) || os.toLowerCase().startsWith(ns.toLowerCase())) {
    return n.length >= o.length ? n : o;
  }
  return o;
}

String? normalizeSpxDate(String raw, {int? defaultYear}) {
  final ymd = dateYmdRe.firstMatch(raw);
  if (ymd != null) {
    final y = int.parse(ymd.group(1)!), m = int.parse(ymd.group(2)!), d = int.parse(ymd.group(3)!);
    if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
      return '$y-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
    }
  }
  final dmy = dateDmyRe.firstMatch(raw);
  if (dmy != null) {
    final day = int.parse(dmy.group(1)!), month = int.parse(dmy.group(2)!);
    var year = int.parse(dmy.group(3)!);
    if (year < 100) year += 2000;
    if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
      return '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
    }
  }
  return null;
}

String _normTime(String h, String m) => '${h.padLeft(2, '0')}:$m';

bool _isNoise(String line) {
  final s = line.trim().toLowerCase();
  if (s.isEmpty) return true;
  if (_noise.contains(s)) return true;
  if (s.startsWith('cần giao') || s.startsWith('đã giao hàng')) return true;
  if (s.startsWith('mã tiếp nhận')) return true;
  return false;
}

/// Màn danh sách Line Haul, gồm cả tab Cần giao / Đã giao hàng.
/// Đồng bộ điều kiện với [isLineHaulList] trong SpxAccessibilityService.kt.
bool isLineHaulList(String text) {
  if (!tripCodeRe.hasMatch(text)) return false;
  if (text.contains('Line Haul') || text.contains('Chuyến xe')) return true;
  if (text.contains('Cần giao')) return true;
  if (RegExp(r'Đã giao hàng\s*\(\d+\)').hasMatch(text)) return true;
  if (stationsRe.hasMatch(text) && !text.contains('Thông tin nhiệm vụ')) return true;
  return false;
}

bool looksLikeLineHaul(String text) {
  if (isLineHaulList(text)) return true;
  return text.contains('Thông tin nhiệm vụ');
}

/// Màn Line Haul (danh sách thẻ).
List<SpxParsedTrip> parseSpxScreen(String text, {DateTime? now}) {
  now ??= DateTime.now();
  final today = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  final matches = tripCodeRe.allMatches(text).toList();
  if (matches.isEmpty) return [];
  final seen = <String>{};
  final out = <SpxParsedTrip>[];
  for (var i = 0; i < matches.length; i++) {
    final code = matches[i].group(0)!.toUpperCase();
    if (!seen.add(code)) continue;
    final beforeStart = i == 0 ? 0 : matches[i - 1].end;
    final before = text.substring(beforeStart, matches[i].start);
    final afterEnd = i + 1 < matches.length ? matches[i + 1].start : text.length;
    final after = text.substring(matches[i].end, afterEnd);
    final found = _dateBeforeCode(before) ?? _dateBeforeStations(after);
    final date = found ?? today;
    final stations = _stationsOf(after);
    final stops = _stopsOf(after);
    if (namedStopCount(stops) < 1) continue;
    out.add(SpxParsedTrip(code: code, date: date, stops: stops, stations: stations.isEmpty ? '${stops.length} Trạm' : '$stations Trạm', rawText: text, dateGuessed: found == null));
  }
  return out;
}

String? _dateBeforeCode(String before) {
  // Ngày nằm bên trái mã trip trên cùng hàng. Lấy mốc ngày cuối trong đoạn trước mã.
  String? best;
  var bestAt = -1;
  for (final m in dateYmdRe.allMatches(before)) {
    final n = normalizeSpxDate(m.group(0)!);
    if (n != null && m.start >= bestAt) { best = n; bestAt = m.start; }
  }
  for (final m in dateDmyRe.allMatches(before)) {
    final n = normalizeSpxDate(m.group(0)!);
    if (n != null && m.start >= bestAt) { best = n; bestAt = m.start; }
  }
  return best;
}

String? _dateBeforeStations(String after) {
  // Only use a date at the start of `after` (unusual). Dates after "N Trạm" belong to the next card.
  final st = stationsRe.firstMatch(after);
  final region = st == null ? after : after.substring(0, st.start);
  return normalizeSpxDate(region);
}

String _stationsOf(String after) {
  String? last;
  for (final m in stationsRe.allMatches(after)) {
    last = m.group(1);
  }
  return last ?? '';
}

List<SpxStop> _stopsOf(String after) {
  // Cắt trước "N Trạm" (và ngày của thẻ sau) để không lẫn thẻ kế.
  var body = after;
  final st = stationsRe.firstMatch(body);
  if (st != null) body = body.substring(0, st.start);
  final lines = <String>[];
  for (final raw in body.split(RegExp(r'[\r\n]+'))) {
    var line = raw.trim();
    if (line.isEmpty || _isNoise(line)) continue;
    if (normalizeSpxDate(line) != null && timeRe.firstMatch(line) == null && !line.contains('Hub') && !line.contains('SOC')) continue;
    lines.add(line);
  }
  // Gộp dòng bị cắt: "50-HCM Thu Duc/" + "Linh Trung Hub"
  final merged = <String>[];
  for (final line in lines) {
    if (merged.isNotEmpty && _isPlaceContinuation(merged.last, line)) {
      final prev = merged.removeLast();
      final join = prev.endsWith('/') ? '$prev$line' : '$prev $line';
      merged.add(join.replaceAll(RegExp(r'\s+'), ' ').replaceAll('/ ', '/'));
    } else {
      merged.add(line);
    }
  }

  final times = <String>[];
  final timeIdx = <int>{};
  for (var i = 0; i < merged.length; i++) {
    final tm = timeRe.allMatches(merged[i]).toList();
    if (tm.isEmpty) continue;
    for (final m in tm) {
      times.add(_normTime(m.group(1)!, m.group(2)!));
      timeIdx.add(i);
    }
  }

  final placeLines = <String>[];
  for (var i = 0; i < merged.length; i++) {
    if (timeIdx.contains(i)) {
      final tm = timeRe.allMatches(merged[i]).toList();
      if (tm.length >= 2) {
        // "14:00 50-HCM D2 Hub → 18:20 BD B Mega SOC" trên cùng một dòng
        for (var k = 0; k < tm.length; k++) {
          final start = tm[k].end;
          final end = k + 1 < tm.length ? tm[k + 1].start : merged[i].length;
          final rest = merged[i]
              .substring(start, end)
              .replaceAll(RegExp(r'^[\s\-|→>▸•]+'), '')
              .replaceAll(RegExp(r'[\s\-|→>▸•]+$'), '')
              .trim();
          if (rest.length >= 3 && _looksLikePlace(rest)) placeLines.add(rest);
        }
      } else {
        // "10:00 BD B Mega SOC" trên cùng dòng
        final rest = merged[i].replaceAll(timeRe, '').replaceAll(RegExp(r'^[\s\-|→>▸•]+'), '').trim();
        if (rest.length >= 3 && _looksLikePlace(rest)) placeLines.add(rest);
      }
      continue;
    }
    if (_looksLikePlace(merged[i])) placeLines.add(merged[i]);
  }

  if (times.isEmpty) return const [];

  // Bố cục hàng: tất cả giờ rồi tất cả nơi. Không đệm ô trống theo "N Trạm".
  if (times.isEmpty && placeLines.isEmpty) return const [];
  final n = times.length > placeLines.length ? times.length : placeLines.length;
  final stops = <SpxStop>[
    for (var i = 0; i < n; i++)
      SpxStop(time: i < times.length ? times[i] : '', name: i < placeLines.length ? placeLines[i] : ''),
  ];
  var end = stops.length;
  while (end > 0 && stops[end - 1].name.trim().isEmpty) {
    end--;
  }
  return stops.sublist(0, end);
}

bool _looksLikePlace(String s) {
  final t = s.trim();
  if (t.length < 3) return false;
  if (_isNoise(t)) return false;
  if (RegExp(r'^\d+$').hasMatch(t)) return false;
  if (stationsRe.hasMatch(t) && t.length < 12) return false;
  return true;
}

bool _looksLikeNewPlace(String s) {
  final t = s.trim();
  return RegExp(r'^\d{2}-[A-Z]{3}', caseSensitive: false).hasMatch(t) ||
      t.startsWith('HCM ') ||
      t.startsWith('BD ') ||
      t.startsWith('51-') ||
      t.startsWith('50-');
}

bool _isPlaceContinuation(String prev, String next) {
  if (timeRe.hasMatch(prev) || timeRe.hasMatch(next) || stationsRe.hasMatch(next) || tripCodeRe.hasMatch(next)) return false;
  if (normalizeSpxDate(next) != null) return false;
  if (_isNoise(next)) return false;
  if (_looksLikeNewPlace(next)) return false;
  final p = prev.trim();
  if (p.endsWith('/')) return true;
  // "51-HCM Go" + "Vap/Pham …" — dòng sau không phải nơi mới.
  if (!p.contains('Hub') && !p.contains('SOC') && p.length < 36 &&
      (next.contains('Hub') || next.contains('SOC') || next.startsWith('Vap/') || next.startsWith('Linh') || next.startsWith('Hung') || isTruncated(p))) {
    return true;
  }
  return false;
}

bool isMissionDetail(String text) => text.contains('Thông tin nhiệm vụ');

/// Màn chi tiết "Thông tin nhiệm vụ" (không có mã trip).
SpxMissionDetail? parseSpxMissionDetail(String text) {
  if (!isMissionDetail(text)) return null;
  final names = <String>[];
  // "1 51-HCM …" hoặc dòng số rồi dòng tên.
  final numbered = RegExp(r'(^|\n)\s*(\d{1,2})\s*[.)]?\s*(.+)', multiLine: true);
  final candidates = <int, String>{};
  for (final m in numbered.allMatches(text)) {
    final i = int.parse(m.group(2)!);
    var name = m.group(3)!.trim();
    if (name.toLowerCase().startsWith('đã giao')) continue;
    if (_isNoise(name)) continue;
    if (normalizeSpxDate(name) != null && !_looksLikePlace(name)) continue;
    // bỏ mũi tên / icon
    name = name.replaceAll(RegExp(r'^[→>\s]+'), '').trim();
    if (_looksLikePlace(name) && i >= 1 && i <= 20 && !candidates.containsKey(i)) {
      candidates[i] = name;
    }
  }
  if (candidates.isNotEmpty) {
    final keys = candidates.keys.toList()..sort();
    // Chỉ lấy chuỗi số liên tiếp bắt đầu từ 1.
    for (final k in keys) {
      if (k != names.length + 1) break;
      names.add(candidates[k]!);
    }
  }
  String? dTime, dDate;
  final delivered = RegExp(r'Đã giao hàng[^\n]*?(\d{1,2}:\d{2})?[^\n]*?(\d{1,2}[/-]\d{1,2}[/-]\d{2,4}|\d{4}[/-]\d{1,2}[/-]\d{1,2})?', caseSensitive: false).firstMatch(text);
  if (delivered != null) {
    dTime = delivered.group(1);
    if (delivered.group(2) != null) dDate = normalizeSpxDate(delivered.group(2)!);
  }
  // Giờ/ngày có thể tách dòng: "Đã giao hàng" / "22:19" / "22-11-2026"
  if (dDate == null || dTime == null) {
    final after = text.split('Đã giao hàng').skip(1).take(1).join();
    dTime ??= timeRe.firstMatch(after) == null ? null : _normTime(timeRe.firstMatch(after)!.group(1)!, timeRe.firstMatch(after)!.group(2)!);
    dDate ??= normalizeSpxDate(after);
  }
  if (names.length < 2) return null;
  return SpxMissionDetail(names: names, deliveredTime: dTime, deliveredDate: dDate, rawText: text);
}

/// Nâng tên trạm bị cắt trên chuyến chờ bằng tên đầy đủ hơn từ màn chi tiết.
/// Không yêu cầu cùng số lượng: kết quả lấy đủ danh sách chi tiết, giờ thiếu để trống.
List<SpxStop> mergeStopsWithDetail(List<SpxStop> stops, List<String> detailNames) {
  if (detailNames.isEmpty) return stops;
  if (stops.isEmpty) return [for (final n in detailNames) SpxStop(name: n)];
  if (stops.length == detailNames.length) {
    return [for (var i = 0; i < stops.length; i++) stops[i].copyWith(name: upgradePlaceName(stops[i].name, detailNames[i]))];
  }
  final used = <int>{};
  int? matchIndex(String name) {
    final a = stripEllipsis(name).toLowerCase();
    if (a.isEmpty) return null;
    for (var i = 0; i < detailNames.length; i++) {
      if (used.contains(i)) continue;
      final b = stripEllipsis(detailNames[i]).toLowerCase();
      if (b.isEmpty) continue;
      if (b.startsWith(a) || a.startsWith(b)) return i;
    }
    return null;
  }

  final out = [for (final n in detailNames) SpxStop(time: '', name: n)];
  for (final s in stops) {
    final i = matchIndex(s.name);
    if (i == null) continue;
    used.add(i);
    out[i] = SpxStop(time: s.time, name: upgradePlaceName(s.name, detailNames[i]));
  }
  return out;
}
