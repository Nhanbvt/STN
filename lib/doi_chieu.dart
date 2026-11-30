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
  const DoiChieuResult({required this.month, required this.scanned, required this.thieu, required this.saiNgay, required this.soChuaThay, required this.khop, this.fixed = const []});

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
  final soChua = <Trip>[];
  for (final t in soTrips) {
    if (!normYmd(t.date).startsWith(month)) continue;
    final c = tripCodeOf(t.note)?.toUpperCase();
    if (c == null) continue;
    final s = scanBy[c];
    if (s == null) {
      soChua.add(t);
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
  return DoiChieuResult(month: month, scanned: inMonth, thieu: thieu, saiNgay: sai, soChuaThay: soChua, khop: khop, fixed: fixed);
}
