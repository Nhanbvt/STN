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
      // Ngày đoán (thẻ bị cắt mép) không lưu, để không ghi đè ngày thật đã quét trước đó.
      cardDate: t.dateGuessed ? '' : t.date,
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
  final List<SpxScan> scanned; // thẻ thuộc tháng (theo ngày SPX, hoặc theo ngày sổ khi đã khớp mã)
  final List<SpxScan> thieu; // SPX có, cả sổ không có mã này (cũng không có mã gần giống)
  final List<DoiChieuPair> saiNgay; // khớp mã, khác ngày tính (cờ phụ)
  final List<Trip> soChuaThay; // sổ có mã, không thẻ nào khớp, ngày nằm trong khoảng đã quét
  final List<DoiChieuPair> khop; // khớp mã, đúng ngày
  final List<DoiChieuFixed> fixed; // đã sửa trong màn này, còn Hoàn tác được
  /// Sổ có mã nhưng ngày nằm ngoài khoảng đã quét: chưa cuộn tới, không tính là lệch.
  final List<Trip> chuaQuetToi;
  /// Thẻ thiếu trong sổ có thể là chuyến sổ chưa ghi mã (cùng ngày, cùng tuyến): mã thẻ → chuyến. Chỉ gợi ý.
  final Map<String, Trip> goiYKhongMa;
  /// Mã trong sổ có thể gõ sai: thẻ SPX (đúng) ↔ chuyến sổ có mã gần giống (lệch 1 ký tự). Chỉ gợi ý.
  final List<DoiChieuPair> goSai;
  const DoiChieuResult({required this.month, required this.scanned, required this.thieu, required this.saiNgay, required this.soChuaThay, required this.khop, this.fixed = const [], this.chuaQuetToi = const [], this.goiYKhongMa = const {}, this.goSai = const []});

  /// Chuyến chưa quét tới nằm trước ngày quét sớm nhất (tab Đã giao hàng mới nhất ở trên, cuộn xuống là cũ hơn).
  List<Trip> get chuaQuetToiTruoc => [for (final t in chuaQuetToi) if (fromDate != null && normYmd(t.date).compareTo(fromDate!) < 0) t];
  List<Trip> get chuaQuetToiSau => [for (final t in chuaQuetToi) if (toDate != null && normYmd(t.date).compareTo(toDate!) > 0) t];
  /// Ngày sớm nhất cần cuộn tới để đối chiếu hết phần còn lại.
  String? get cuonToiNgay {
    final d = [for (final t in chuaQuetToiTruoc) normYmd(t.date)]..sort();
    return d.isEmpty ? null : d.first;
  }

  /// Số thẻ khớp mã với sổ (đúng ngày + lệch ngày).
  int get khopMa => khop.length + saiNgay.length;
  /// Cần xem về mã (ưu tiên): thiếu trong sổ + mã có thể gõ sai.
  int get canXemMa => thieu.length + goSai.length;
  int get canXem => canXemMa + saiNgay.length;
  List<String> get _dates => [for (final s in scanned) if (s.effectiveDate.startsWith(month)) s.effectiveDate]..sort();
  String? get fromDate => _dates.isEmpty ? null : _dates.first;
  String? get toDate => _dates.isEmpty ? null : _dates.last;
}

/// Nhóm chuyến sổ trùng mã trip (mọi tháng), cũ trước. Chỉ để liệt kê cho anh xem, không tự xoá.
List<List<Trip>> tripsTrungMa(List<Trip> soTrips) {
  final by = <String, List<Trip>>{};
  for (final t in soTrips) {
    final c = tripCodeOf(t.note);
    if (c != null) by.putIfAbsent(normCode(c), () => []).add(t);
  }
  return [
    for (final g in by.values)
      if (g.length > 1) (List.of(g)..sort((a, b) => normYmd(a.date).compareTo(normYmd(b.date))))
  ];
}

/// Chuẩn hoá mã để so: bỏ khoảng trắng, viết hoa.
String normCode(String s) => s.replaceAll(RegExp(r'\s+'), '').toUpperCase();

String _confusable(String s) => s.replaceAll('O', '0').replaceAll('I', '1');

/// Hai mã gần giống (sổ có thể gõ sai): nhầm O/0, I/1; hoặc lệch đúng 1 ký tự (thay, thừa, thiếu).
bool codeNear(String a, String b) {
  a = normCode(a);
  b = normCode(b);
  if (a == b) return false;
  final x = _confusable(a), y = _confusable(b);
  if (x == y) return true;
  if (x.length == y.length) {
    var d = 0;
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i] && ++d > 1) return false;
    }
    return d == 1;
  }
  if ((x.length - y.length).abs() != 1) return false;
  final s = x.length < y.length ? x : y, l = x.length < y.length ? y : x;
  for (var i = 0; i < l.length; i++) {
    if (l.substring(0, i) + l.substring(i + 1) == s) return true;
  }
  return false;
}

int? _dayGap(String a, String b) {
  final x = DateTime.tryParse(normYmd(a)), y = DateTime.tryParse(normYmd(b));
  if (x == null || y == null) return null;
  return x.difference(y).inDays.abs();
}

/// Chia nhóm cho [month] (yyyy-MM). So theo MÃ TRIP trước, trên toàn bộ sổ (mọi tháng); ngày chỉ là cờ phụ.
/// SPX là chuẩn: sổ có thể ghi sai ngày hay gõ sai mã.
DoiChieuResult doiChieu(String month, List<SpxScan> scans, List<Trip> soTrips, {List<DateFix> fixes = const []}) {
  final byCode = <String, List<Trip>>{};
  for (final t in soTrips) {
    final c = tripCodeOf(t.note);
    if (c == null) continue;
    byCode.putIfAbsent(normCode(c), () => []).add(t);
  }
  // Mỗi mã một thẻ (ưu tiên thẻ đã có ngày hoàn thành).
  final scanBy = <String, SpxScan>{};
  for (final s in scans) {
    final k = normCode(s.code);
    if (k.isEmpty) continue;
    final o = scanBy[k];
    if (o == null || (!o.confirmed && s.confirmed) || (o.cardDate.isEmpty && s.cardDate.isNotEmpty && o.confirmed == s.confirmed)) scanBy[k] = s;
  }

  Trip pick(List<Trip> list, String eff) {
    for (final t in list) {
      if (normYmd(t.date) == eff) return t;
    }
    final inM = list.where((t) => normYmd(t.date).startsWith(month)).toList();
    final pool = inM.isNotEmpty ? inM : list;
    pool.sort((a, b) => (_dayGap(a.date, eff) ?? 9999).compareTo(_dayGap(b.date, eff) ?? 9999));
    return pool.first;
  }

  final scanned = <SpxScan>[];
  final khop = <DoiChieuPair>[];
  final sai = <DoiChieuPair>[];
  final unmatched = <SpxScan>[];
  final matchedTrips = <Trip>{};
  for (final e in scanBy.entries) {
    final s = e.value;
    final eff = s.effectiveDate;
    final list = byCode[e.key];
    if (list != null && list.isNotEmpty) {
      final t = pick(List.of(list), eff);
      matchedTrips.addAll(list);
      final inMonth = eff.startsWith(month) || normYmd(t.date).startsWith(month);
      if (!inMonth) continue;
      scanned.add(s);
      if (eff.isEmpty || normYmd(t.date) == eff) {
        khop.add(DoiChieuPair(s, t));
      } else {
        sai.add(DoiChieuPair(s, t));
      }
    } else if (eff.startsWith(month)) {
      scanned.add(s);
      unmatched.add(s);
    }
  }

  // Mã gần giống: chỉ ghép thẻ chưa khớp với chuyến sổ có mã chưa thẻ nào khớp, ngày cách ≤ 3 hôm, duy nhất hai chiều.
  final freeCoded = [
    for (final l in byCode.entries)
      if (!scanBy.containsKey(l.key)) ...l.value,
  ];
  final cand = <SpxScan, List<Trip>>{};
  final rev = <Trip, int>{};
  for (final s in unmatched) {
    final c = [
      for (final t in freeCoded)
        if (codeNear(s.code, tripCodeOf(t.note)!) && ((_dayGap(t.date, s.effectiveDate) ?? 0) <= 3 || (_dayGap(t.date, s.cardDate) ?? 0) <= 3)) t
    ];
    cand[s] = c;
    for (final t in c) {
      rev[t] = (rev[t] ?? 0) + 1;
    }
  }
  final goSai = <DoiChieuPair>[];
  final goSaiTrips = <Trip>{};
  final thieu = <SpxScan>[];
  for (final s in unmatched) {
    final c = cand[s]!;
    if (c.length == 1 && rev[c.single] == 1) {
      goSai.add(DoiChieuPair(s, c.single));
      goSaiTrips.add(c.single);
    } else {
      thieu.add(s);
    }
  }

  int byEff(SpxScan a, SpxScan b) => a.effectiveDate == b.effectiveDate ? a.code.compareTo(b.code) : a.effectiveDate.compareTo(b.effectiveDate);
  scanned.sort(byEff);
  thieu.sort(byEff);
  khop.sort((a, b) => byEff(a.scan, b.scan));
  sai.sort((a, b) => byEff(a.scan, b.scan));
  goSai.sort((a, b) => byEff(a.scan, b.scan));

  // "Sổ có, SPX chưa thấy": chỉ chuyến sổ trong tháng có mã mà không thẻ nào khớp, và nằm trong khoảng đã quét.
  final eff = [for (final s in scanned) if (s.effectiveDate.startsWith(month)) s.effectiveDate]..sort();
  final from = eff.isEmpty ? null : eff.first, to = eff.isEmpty ? null : eff.last;
  final soChua = <Trip>[];
  final chuaToi = <Trip>[];
  for (final t in soTrips) {
    final d = normYmd(t.date);
    if (!d.startsWith(month)) continue;
    final c = tripCodeOf(t.note);
    if (c == null || matchedTrips.contains(t) || goSaiTrips.contains(t)) continue;
    if (from != null && d.compareTo(from) >= 0 && d.compareTo(to!) <= 0) {
      soChua.add(t);
    } else {
      chuaToi.add(t);
    }
  }
  soChua.sort((a, b) => normYmd(a.date).compareTo(normYmd(b.date)));
  chuaToi.sort((a, b) => normYmd(a.date).compareTo(normYmd(b.date)));
  final fixed = <DoiChieuFixed>[
    for (final f in fixes)
      if (!f.undone && (f.newDate.startsWith(month) || f.oldDate.startsWith(month))) DoiChieuFixed(scanBy[normCode(f.code)], f),
  ];
  return DoiChieuResult(
    month: month,
    scanned: scanned,
    thieu: thieu,
    saiNgay: sai,
    soChuaThay: soChua,
    khop: khop,
    fixed: fixed,
    chuaQuetToi: chuaToi,
    goiYKhongMa: matchUncoded(thieu, soTrips),
    goSai: goSai,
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
    // Cùng tuyến: thẻ có nơi đi/đến thì chuyến sổ phải giống tên (sổ có thể ghi tắt).
    if (s.depPlace.isNotEmpty && s.arrPlace.isNotEmpty) {
      c = [for (final t in c) if (_placeLike(t.fromText, s.depPlace) && t.to.any((x) => _placeLike(x, s.arrPlace))) t];
    } else if (s.depPlace.isNotEmpty) {
      c = [for (final t in c) if (_placeLike(t.fromText, s.depPlace)) t];
    }
    if (c.length == 1) {
      out[s.code] = c.single;
      used.add(c.single);
    }
  }
  return out;
}

/// Sửa mã gõ sai trong sổ thành mã SPX (chỉ đổi mã trong ghi chú; ngày, nơi, giá giữ nguyên).
TripSync? proposeCodeFix(SpxScan s, Trip t) {
  if (t.id == null) return null;
  final m = tripCodeRe.firstMatch(t.note);
  if (m == null) return null;
  final newNote = t.note.replaceRange(m.start, m.end, s.code.toUpperCase());
  if (newNote == t.note) return null;
  return TripSync(tripId: t.id!, code: s.code.toUpperCase(), oldDate: t.date, newDate: normYmd(t.date), oldNote: t.note, newNote: newNote, oldFrom: t.from, newFrom: t.from, oldTo: t.to, newTo: t.to);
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

/// Tạo đề xuất đồng bộ. Mặc định (Bước 2) CHỈ ngày hoàn thành, và điền mã cho chuyến sổ chưa có mã.
/// [full] = thêm giờ đi/đến (ghi chú) và nơi đi/nơi đến — tạm tắt trên màn ("tính sau").
/// Tên trạm bị cắt ("…") hoặc thiếu trạm thì giữ nơi cũ. Giá giữ nguyên.
TripSync? proposeSync(SpxScan s, Trip t, {bool full = false}) {
  if (t.id == null) return null;
  final stops = s.stops.length >= 2
      ? s.stops
      : [SpxStop(time: s.depTime, name: s.depPlace), if (s.arrPlace.isNotEmpty || s.arrTime.isNotEmpty) SpxStop(time: s.arrTime, name: s.arrPlace)];
  final oldCode = tripCodeOf(t.note);
  if (oldCode != null && oldCode.toUpperCase() != s.code.toUpperCase()) return null;
  var newNote = full ? formatSpxNote(s.code, stops) : (oldCode == null ? s.code.toUpperCase() : t.note);
  if (oldCode == null && t.note.trim().isNotEmpty) newNote = '$newNote · ${t.note.trim()}';
  var newFrom = t.from, newTo = t.to;
  final named = stops.where((e) => e.name.trim().isNotEmpty).toList();
  final complete = named.length >= 2 && named.length == stops.length && !stops.any((e) => isTruncated(e.name));
  if (full && complete) {
    newFrom = [stops.first.name.trim()];
    newTo = [stops.last.name.trim(), for (var i = 1; i < stops.length - 1; i++) stops[i].name.trim()];
  }
  final eff = s.effectiveDate;
  final x = TripSync(
    tripId: t.id!,
    code: s.code,
    oldDate: t.date,
    newDate: eff.isEmpty ? normYmd(t.date) : eff,
    oldNote: t.note,
    newNote: newNote,
    oldFrom: t.from,
    newFrom: newFrom,
    oldTo: t.to,
    newTo: newTo,
  );
  return x.hasChange ? x : null;
}

/// Đề xuất cho "Đồng bộ tất cả": chỉ chuyến đã KHỚP MÃ mà lệch ngày/giờ/nơi.
/// Gợi ý (mã gõ sai, chuyến chưa mã) không gộp vào, anh tự bấm từng chuyến.
List<TripSync> proposeAll(DoiChieuResult r) {
  final out = <TripSync>[];
  final seen = <int>{};
  for (final p in r.saiNgay) {
    final x = proposeSync(p.scan, p.trip);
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

/// Một dòng thống kê lệch giữa sổ và tab Đã giao hàng (để anh dò bằng mã trip).
class DiffRow {
  final String code, date, from, to;
  /// Tiền trong sổ (null nếu chuyến chưa có trong sổ).
  final int? price;
  /// Ghi chú phụ, ví dụ mã gần giống bên kia.
  final String hint;
  const DiffRow({required this.code, required this.date, required this.from, required this.to, this.price, this.hint = ''});
}

/// Hai danh sách thống kê, so MÃ TRIP trước và chỉ trong khoảng đã quét (giống [doiChieu]):
/// [soCo] = sổ có, Đã giao không có; [daGiaoCo] = Đã giao có, sổ không có.
/// Mã có thể gõ sai được liệt kê ở cả hai bên, kèm mã gần giống để anh dò.
class DiffLists {
  final List<DiffRow> soCo, daGiaoCo;
  const DiffLists(this.soCo, this.daGiaoCo);
}

DiffLists diffLists(DoiChieuResult r) {
  DiffRow fromTrip(Trip t, {String hint = ''}) => DiffRow(
        code: tripCodeOf(t.note) ?? '',
        date: normYmd(t.date),
        from: t.fromText,
        to: t.toText,
        price: t.price,
        hint: hint,
      );
  DiffRow fromScan(SpxScan s, {String hint = ''}) => DiffRow(
        code: s.code.toUpperCase(),
        date: s.effectiveDate,
        from: s.depPlace,
        to: s.arrPlace,
        hint: hint,
      );
  final soCo = <DiffRow>[
    for (final t in r.soChuaThay) fromTrip(t),
    for (final p in r.goSai) fromTrip(p.trip, hint: 'gần giống ${p.scan.code.toUpperCase()} bên Đã giao'),
  ];
  final daGiaoCo = <DiffRow>[
    for (final s in r.thieu)
      fromScan(s, hint: r.goiYKhongMa[s.code] == null ? '' : 'sổ có chuyến ${_dmY(r.goiYKhongMa[s.code]!.date)} chưa ghi mã'),
    for (final p in r.goSai) fromScan(p.scan, hint: 'gần giống ${tripCodeOf(p.trip.note) ?? ''} trong sổ'),
  ];
  int by(DiffRow a, DiffRow b) => a.date == b.date ? a.code.compareTo(b.code) : a.date.compareTo(b.date);
  soCo.sort(by);
  daGiaoCo.sort(by);
  return DiffLists(soCo, daGiaoCo);
}

/// Thống kê đầu màn Đối chiếu, trong khoảng đã quét [from]..[to].
class ScanStats {
  final String? from, to;
  /// Số chuyến app Tài xế quét được (trong khoảng đã quét).
  final int spx;
  /// Số chuyến STN đã lưu trong cùng khoảng ngày (cả chuyến chưa ghi mã).
  final int so;
  final int khopMa, soOnly, daGiaoOnly;
  const ScanStats({this.from, this.to, required this.spx, required this.so, required this.khopMa, required this.soOnly, required this.daGiaoOnly});
}

ScanStats scanStats(DoiChieuResult r, List<Trip> soTrips) {
  final from = r.fromDate, to = r.toDate;
  final so = from == null
      ? 0
      : soTrips.where((t) {
          final d = normYmd(t.date);
          return d.compareTo(from) >= 0 && d.compareTo(to!) <= 0;
        }).length;
  final d = diffLists(r);
  return ScanStats(from: from, to: to, spx: r.scanned.length, so: so, khopMa: r.khopMa, soOnly: d.soCo.length, daGiaoOnly: d.daGiaoCo.length);
}

/// Số chuyến sổ theo ngày (mọi chuyến, kể cả chưa ghi mã): gửi sang native để thông báo "Đủ rồi" ghi số sổ đã lưu.
Map<String, int> soDayCounts(List<Trip> soTrips) {
  final m = <String, int>{};
  for (final t in soTrips) {
    final d = normYmd(t.date);
    m[d] = (m[d] ?? 0) + 1;
  }
  return m;
}
