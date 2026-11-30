/// Đối chiếu chuyến SPX (tab Đã giao hàng) với sổ theo tháng. Phần thuần logic, không đụng DB/UI.
library;

import 'db.dart' show Trip;
import 'spx_parser.dart';

String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

int? _minutes(String hhmm) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm.trim());
  if (m == null) return null;
  return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
}

/// Chuẩn hoá ngày sổ (có thể là yyyy-MM-dd hoặc yyyy-M-d) về yyyy-MM-dd.
String normYmd(String s) {
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s.trim());
  if (m == null) return s.trim();
  return '${m.group(1)}-${m.group(2)!.padLeft(2, '0')}-${m.group(3)!.padLeft(2, '0')}';
}

/// Một thẻ chuyến đã quét từ SPX.
class SpxScan {
  final String code;
  final String cardDate; // ngày trên thẻ (yyyy-MM-dd)
  final String depTime, arrTime, depPlace, arrPlace;
  final List<SpxStop> stops;
  final String? doneDate, doneTime; // từ "Đã giao hàng HH:MM DD-MM-YYYY" (Thông tin nhiệm vụ)
  final String seenAt;
  const SpxScan({
    required this.code,
    required this.cardDate,
    this.depTime = '',
    this.arrTime = '',
    this.depPlace = '',
    this.arrPlace = '',
    this.stops = const [],
    this.doneDate,
    this.doneTime,
    this.seenAt = '',
  });

  /// Đã có ngày "Đã giao hàng" chuẩn từ màn Thông tin nhiệm vụ.
  bool get confirmed => doneDate != null && doneDate!.isNotEmpty;

  /// Ngày tính chuyến: ngày hoàn thành; nếu chưa có thì ngày thẻ, cộng 1 ngày khi giờ đến nhỏ hơn giờ đi (qua đêm).
  String get effectiveDate {
    if (confirmed) return doneDate!;
    final d = DateTime.tryParse(cardDate);
    if (d == null) return cardDate;
    final a = _minutes(depTime), b = _minutes(arrTime);
    if (a != null && b != null && b < a) return _ymd(DateTime(d.year, d.month, d.day + 1));
    return _ymd(d);
  }

  String get effectiveTime => confirmed ? (doneTime ?? '') : arrTime;
  String get routeText => '${depPlace.isEmpty ? '?' : depPlace} > ${arrPlace.isEmpty ? '?' : arrPlace}';

  SpxScan copyWith({String? cardDate, String? depTime, String? arrTime, String? depPlace, String? arrPlace, List<SpxStop>? stops, String? doneDate, String? doneTime, String? seenAt}) => SpxScan(
        code: code,
        cardDate: cardDate ?? this.cardDate,
        depTime: depTime ?? this.depTime,
        arrTime: arrTime ?? this.arrTime,
        depPlace: depPlace ?? this.depPlace,
        arrPlace: arrPlace ?? this.arrPlace,
        stops: stops ?? this.stops,
        doneDate: doneDate ?? this.doneDate,
        doneTime: doneTime ?? this.doneTime,
        seenAt: seenAt ?? this.seenAt,
      );

  static SpxScan fromParsed(SpxParsedTrip t, {String seenAt = ''}) {
    final named = t.stops.where((s) => s.name.trim().isNotEmpty).toList();
    final last = t.stops.isEmpty ? const SpxStop() : t.stops.last;
    return SpxScan(
      code: t.code.toUpperCase(),
      cardDate: t.date,
      depTime: t.depTime,
      arrTime: last.time,
      depPlace: t.depPlace,
      arrPlace: named.length < 2 ? '' : named.last.name,
      stops: t.stops,
      seenAt: seenAt,
    );
  }
}

/// Màn "Thông tin nhiệm vụ" không có mã trip: tìm thẻ đã quét tương ứng.
/// Ưu tiên [lastCode] nếu khớp tên trạm; nếu không, chỉ nhận khi đúng một thẻ khớp tên trạm
/// và ngày thẻ nằm trong 0–2 ngày trước ngày giao. Mơ hồ thì bỏ qua (giữ ngày thẻ, gắn nhãn chưa xác nhận).
String? matchDetailToScan(SpxMissionDetail d, List<SpxScan> scans, {String? lastCode}) {
  final done = DateTime.tryParse(d.deliveredDate ?? '');
  if (done == null) return null;
  bool dateOk(SpxScan s) {
    final c = DateTime.tryParse(s.cardDate);
    if (c == null) return true;
    final diff = DateTime(done.year, done.month, done.day).difference(DateTime(c.year, c.month, c.day)).inDays;
    return diff >= 0 && diff <= 2;
  }

  bool namesOk(SpxScan s) {
    final stops = s.stops.length >= 2 ? s.stops : [SpxStop(name: s.depPlace), if (s.arrPlace.isNotEmpty) SpxStop(name: s.arrPlace)];
    return pendingMatchesDetail(stops, d.names);
  }

  final cands = scans.where((s) => dateOk(s) && namesOk(s)).toList();
  if (lastCode != null) {
    final lc = lastCode.trim().toUpperCase();
    for (final s in cands) {
      if (s.code == lc) return s.code;
    }
  }
  if (cands.length == 1) return cands.single.code;
  // Nhiều thẻ cùng tuyến: chỉ nhận nếu đúng một thẻ còn chưa có ngày giao.
  final open = cands.where((s) => !s.confirmed).toList();
  if (open.length == 1) return open.single.code;
  return null;
}

/// Lần sửa ngày sổ từ màn Đối chiếu (để Hoàn tác).
class DateFix {
  final int? id;
  final int tripId;
  final String code, oldDate, newDate, fixedAt;
  final bool undone;
  const DateFix({this.id, required this.tripId, required this.code, required this.oldDate, required this.newDate, this.fixedAt = '', this.undone = false});
}

class DoiChieuPair {
  final SpxScan scan;
  final Trip trip;
  const DoiChieuPair(this.scan, this.trip);
}

class DoiChieuFixed {
  final SpxScan? scan;
  final DateFix fix;
  const DoiChieuFixed(this.scan, this.fix);
}

class DoiChieuResult {
  final String month; // yyyy-MM
  final List<SpxScan> scanned; // thẻ có ngày tính trong tháng
  final List<SpxScan> thieu; // SPX có, sổ chưa có mã
  final List<DoiChieuPair> saiNgay; // sổ có mã nhưng khác ngày tính
  final List<Trip> soChuaThay; // sổ có mã, chưa quét thấy trên SPX
  final List<DoiChieuPair> khop;
  final List<DoiChieuFixed> fixed; // đã sửa trong màn này, còn Hoàn tác được
  /// Sổ có mã nhưng ngày nằm ngoài khoảng đã quét: chưa cuộn tới, không tính là lệch.
  final List<Trip> chuaQuetToi;
  /// Thẻ thiếu trong sổ có thể là chuyến sổ chưa ghi mã (cùng ngày, cùng nơi): mã thẻ → chuyến.
  final Map<String, Trip> goiYKhongMa;
  const DoiChieuResult({required this.month, required this.scanned, required this.thieu, required this.saiNgay, required this.soChuaThay, required this.khop, this.fixed = const [], this.chuaQuetToi = const [], this.goiYKhongMa = const {}});

  /// Chuyến chưa quét tới nằm trước ngày quét sớm nhất (tab Đã giao hàng mới nhất ở trên, cuộn xuống là cũ hơn).
  List<Trip> get chuaQuetToiTruoc => [for (final t in chuaQuetToi) if (fromDate != null && normYmd(t.date).compareTo(fromDate!) < 0) t];
  List<Trip> get chuaQuetToiSau => [for (final t in chuaQuetToi) if (toDate != null && normYmd(t.date).compareTo(toDate!) > 0) t];
  /// Ngày sớm nhất cần cuộn tới để đối chiếu hết phần còn lại.
  String? get cuonToiNgay {
    final d = [for (final t in chuaQuetToiTruoc) normYmd(t.date)]..sort();
    return d.isEmpty ? null : d.first;
  }

  int get canXem => thieu.length + saiNgay.length;
  String? get fromDate => scanned.isEmpty ? null : (scanned.map((e) => e.effectiveDate).toList()..sort()).first;
  String? get toDate => scanned.isEmpty ? null : (scanned.map((e) => e.effectiveDate).toList()..sort()).last;
}

/// Chia nhóm cho [month] (yyyy-MM). [soTrips] là toàn bộ sổ (chuyến ghi nhầm sang tháng khác vẫn tìm được).
DoiChieuResult doiChieu(String month, List<SpxScan> scans, List<Trip> soTrips, {List<DateFix> fixes = const []}) {
  final byCode = <String, List<Trip>>{};
  for (final t in soTrips) {
    final c = tripCodeOf(t.note);
    if (c == null) continue;
    byCode.putIfAbsent(c.toUpperCase(), () => []).add(t);
  }
  final scanBy = {for (final s in scans) s.code.toUpperCase(): s};
  final inMonth = scans.where((s) => s.effectiveDate.startsWith(month)).toList()
    ..sort((a, b) => a.effectiveDate == b.effectiveDate ? a.code.compareTo(b.code) : a.effectiveDate.compareTo(b.effectiveDate));

  final thieu = <SpxScan>[];
  final sai = <DoiChieuPair>[];
  final khop = <DoiChieuPair>[];
  final seenSai = <int?>{};
  for (final s in inMonth) {
    final list = byCode[s.code] ?? const <Trip>[];
    if (list.isEmpty) {
      thieu.add(s);
      continue;
    }
    final eff = s.effectiveDate;
    final same = list.where((t) => normYmd(t.date) == eff);
    if (same.isNotEmpty) {
      khop.add(DoiChieuPair(s, same.first));
    } else {
      sai.add(DoiChieuPair(s, list.first));
      seenSai.add(list.first.id ?? list.first.hashCode);
    }
  }
  // Sổ ghi trong tháng này nhưng SPX tính sang tháng khác: cũng là sai ngày.
  // "Sổ có, SPX chưa thấy" chỉ tính trong khoảng ngày đã quét; ngoài khoảng là chưa cuộn tới.
  final eff = [for (final s in inMonth) s.effectiveDate]..sort();
  final from = eff.isEmpty ? null : eff.first, to = eff.isEmpty ? null : eff.last;
  final soChua = <Trip>[];
  final chuaToi = <Trip>[];
  for (final t in soTrips) {
    final d = normYmd(t.date);
    if (!d.startsWith(month)) continue;
    final c = tripCodeOf(t.note)?.toUpperCase();
    if (c == null) continue;
    final s = scanBy[c];
    if (s == null) {
      if (from != null && d.compareTo(from) >= 0 && d.compareTo(to!) <= 0) {
        soChua.add(t);
      } else {
        chuaToi.add(t);
      }
      continue;
    }
    if (!s.effectiveDate.startsWith(month) && !seenSai.contains(t.id ?? t.hashCode)) {
      sai.add(DoiChieuPair(s, t));
      seenSai.add(t.id ?? t.hashCode);
    }
  }
  soChua.sort((a, b) => normYmd(a.date).compareTo(normYmd(b.date)));
  final fixed = <DoiChieuFixed>[
    for (final f in fixes)
      if (!f.undone && (f.newDate.startsWith(month) || f.oldDate.startsWith(month))) DoiChieuFixed(scanBy[f.code.toUpperCase()], f),
  ];
  chuaToi.sort((a, b) => normYmd(a.date).compareTo(normYmd(b.date)));
  return DoiChieuResult(
    month: month,
    scanned: inMonth,
    thieu: thieu,
    saiNgay: sai,
    soChuaThay: soChua,
    khop: khop,
    fixed: fixed,
    chuaQuetToi: chuaToi,
    goiYKhongMa: matchUncoded(thieu, soTrips),
  );
}

bool _placeLike(String a, String b) {
  final x = stripEllipsis(a).toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  final y = stripEllipsis(b).toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  if (x.isEmpty || y.isEmpty) return false;
  return x.startsWith(y) || y.startsWith(x) || x.contains(y) || y.contains(x);
}

/// Ghép thẻ thiếu trong sổ với chuyến sổ chưa ghi mã: cùng ngày tính (hoặc ngày thẻ).
/// Nhiều ứng viên thì lọc theo nơi đi/đến; vẫn mơ hồ thì không gợi ý. Mỗi chuyến sổ chỉ ghép một thẻ.
Map<String, Trip> matchUncoded(List<SpxScan> thieu, List<Trip> soTrips) {
  final free = [for (final t in soTrips) if (tripCodeOf(t.note) == null) t];
  final used = <Trip>{};
  final out = <String, Trip>{};
  for (final s in thieu) {
    var c = [for (final t in free) if (!used.contains(t) && (normYmd(t.date) == s.effectiveDate || normYmd(t.date) == s.cardDate)) t];
    if (c.length > 1) {
      final byPlace = [for (final t in c) if (_placeLike(t.fromText, s.depPlace) && _placeLike(t.toText.split(' + ').first, s.arrPlace)) t];
      c = byPlace;
    }
    if (c.length == 1) {
      out[s.code] = c.single;
      used.add(c.single);
    }
  }
  return out;
}

/// Đề xuất đồng bộ một chuyến sổ theo thẻ SPX. Không bao giờ đổi giá.
class TripSync {
  final int tripId;
  final String code;
  final String oldDate, newDate, oldNote, newNote;
  final List<String> oldFrom, newFrom, oldTo, newTo;
  const TripSync({required this.tripId, required this.code, required this.oldDate, required this.newDate, required this.oldNote, required this.newNote, required this.oldFrom, required this.newFrom, required this.oldTo, required this.newTo});

  bool get dateChanged => normYmd(oldDate) != newDate;
  bool get noteChanged => oldNote != newNote;
  bool get fromChanged => oldFrom.join('\n') != newFrom.join('\n');
  bool get toChanged => oldTo.join('\n') != newTo.join('\n');
  bool get hasChange => dateChanged || noteChanged || fromChanged || toChanged;

  /// Các dòng "cũ → mới" để xác nhận.
  List<String> diffLines() => [
        if (dateChanged) 'Ngày: ${_dmY(oldDate)} → ${_dmY(newDate)}',
        if (noteChanged) 'Mã/giờ: ${oldNote.isEmpty ? '(trống)' : oldNote} → $newNote',
        if (fromChanged) 'Nơi đi: ${_pl(oldFrom)} → ${_pl(newFrom)}',
        if (toChanged) 'Nơi đến: ${_pl(oldTo)} → ${_pl(newTo)}',
      ];
}

String _pl(List<String> l) {
  final x = l.where((e) => e.trim().isNotEmpty).join(' + ');
  return x.isEmpty ? '(trống)' : x;
}

String _dmY(String ymd) {
  final p = normYmd(ymd).split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}' : ymd;
}

/// Tạo đề xuất đồng bộ: ngày hoàn thành, mã + giờ đi/đến (ghi chú), nơi đi/nơi đến.
/// Tên trạm bị cắt ("…") hoặc thiếu trạm thì giữ nơi cũ. Giá giữ nguyên.
TripSync? proposeSync(SpxScan s, Trip t) {
  if (t.id == null) return null;
  final stops = s.stops.length >= 2
      ? s.stops
      : [SpxStop(time: s.depTime, name: s.depPlace), if (s.arrPlace.isNotEmpty || s.arrTime.isNotEmpty) SpxStop(time: s.arrTime, name: s.arrPlace)];
  final oldCode = tripCodeOf(t.note);
  var newNote = formatSpxNote(s.code, stops);
  if (oldCode == null && t.note.trim().isNotEmpty) newNote = '$newNote · ${t.note.trim()}';
  if (oldCode != null && oldCode.toUpperCase() != s.code.toUpperCase()) return null;
  var newFrom = t.from, newTo = t.to;
  final named = stops.where((e) => e.name.trim().isNotEmpty).toList();
  final complete = named.length >= 2 && named.length == stops.length && !stops.any((e) => isTruncated(e.name));
  if (complete) {
    newFrom = [stops.first.name.trim()];
    newTo = [stops.last.name.trim(), for (var i = 1; i < stops.length - 1; i++) stops[i].name.trim()];
  }
  final x = TripSync(
    tripId: t.id!,
    code: s.code,
    oldDate: t.date,
    newDate: s.effectiveDate,
    oldNote: t.note,
    newNote: newNote,
    oldFrom: t.from,
    newFrom: newFrom,
    oldTo: t.to,
    newTo: newTo,
  );
  return x.hasChange ? x : null;
}

/// Đề xuất cho "Đồng bộ tất cả": chuyến sai ngày và chuyến sổ chưa mã đã ghép được.
List<TripSync> proposeAll(DoiChieuResult r) {
  final out = <TripSync>[];
  final seen = <int>{};
  for (final p in r.saiNgay) {
    final x = proposeSync(p.scan, p.trip);
    if (x != null && seen.add(x.tripId)) out.add(x);
  }
  for (final s in r.thieu) {
    final t = r.goiYKhongMa[s.code];
    if (t == null) continue;
    final x = proposeSync(s, t);
    if (x != null && seen.add(x.tripId)) out.add(x);
  }
  return out;
}

/// Bản ghi đồng bộ đã lưu (để Hoàn tác).
class TripSyncLog {
  final int id;
  final int tripId;
  final String batch, code, syncedAt;
  final bool undone;
  final TripSync change;
  const TripSyncLog({required this.id, required this.tripId, required this.batch, required this.code, required this.syncedAt, required this.undone, required this.change});
}
