
import 'check_tien_models.dart';
import 'db.dart';
import 'spx_parser.dart';

class CheckTienPair {
  final CompanyTrip? company;
  final Trip? so;
  const CheckTienPair({this.company, this.so});
  String get code => (company?.codeUp ?? tripCodeOf(so?.note ?? '') ?? '').toUpperCase();
}

class CheckTienMatch {
  final List<CheckTienPair> khop, lech, thieu, chuaCo;
  /// Chuyến trong sổ tháng này chưa ghi mã trip (không tự nối với công ty).
  final List<Trip> khongMa;
  const CheckTienMatch({required this.khop, required this.lech, required this.thieu, required this.chuaCo, this.khongMa = const []});
  /// Đúng tiền nhưng ngày sổ khác ngày công ty — vẫn tính là khớp tiền, không phải lệch tiền.
  List<CheckTienPair> get saiNgay => [for (final p in khop) if (p.so != null && p.company != null && p.so!.date != p.company!.date) p];
  int get companyCount => khop.length + lech.length + thieu.length;
  int get soCount => khop.length + lech.length + chuaCo.length;
  int get pct => companyCount == 0 ? 0 : ((khop.length * 100) / companyCount).round();
  int get soTripMoney => [...khop, ...lech, ...chuaCo].fold<int>(0, (s, p) => s + (p.so?.price ?? 0));
}

/// So từng mã trip công ty với chuyến trong sổ (mã nằm ở ghi chú, vd. "LT0… · 10:00–12:00").
CheckTienMatch matchCompanyWithSo(List<CompanyTrip> company, List<Trip> soTrips) {
  final soBy = <String, List<Trip>>{};
  final khongMa = <Trip>[];
  for (final t in soTrips) {
    final c = tripCodeOf(t.note);
    if (c == null) {
      khongMa.add(t);
      continue;
    }
    soBy.putIfAbsent(c.toUpperCase(), () => []).add(t);
  }
  final used = <Trip>{};
  final khop = <CheckTienPair>[];
  final lech = <CheckTienPair>[];
  final thieu = <CheckTienPair>[];
  for (final ct in company) {
    final list = soBy[ct.codeUp] ?? const <Trip>[];
    if (list.isEmpty) {
      thieu.add(CheckTienPair(company: ct));
      continue;
    }
    Trip? same;
    for (final t in list) {
      if (used.contains(t)) continue;
      if (t.price == ct.feeRound) {
        same = t;
        break;
      }
    }
    same ??= list.where((t) => !used.contains(t)).isEmpty ? null : list.firstWhere((t) => !used.contains(t));
    if (same == null) {
      thieu.add(CheckTienPair(company: ct));
      continue;
    }
    used.add(same);
    if (same.price == ct.feeRound) {
      khop.add(CheckTienPair(company: ct, so: same));
    } else {
      lech.add(CheckTienPair(company: ct, so: same));
    }
  }
  final chuaCo = <CheckTienPair>[];
  for (final e in soBy.entries) {
    for (final t in e.value) {
      if (!used.contains(t)) chuaCo.add(CheckTienPair(so: t));
    }
  }
  return CheckTienMatch(khop: khop, lech: lech, thieu: thieu, chuaCo: chuaCo, khongMa: khongMa);
}
