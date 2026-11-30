
import 'dart:convert';

class CompanyTrip {
  final String code;
  final String date; // yyyy-MM-dd
  final double? km;
  final double fee;
  const CompanyTrip({required this.code, required this.date, this.km, required this.fee});
  String get codeUp => code.trim().toUpperCase();
  int get feeRound => fee.round();
  Map<String, Object?> toJson() => {'code': code, 'date': date, 'km': km, 'fee': fee};
  static CompanyTrip fromJson(Map m) => CompanyTrip(
        code: '${m['code']}',
        date: '${m['date']}',
        km: (m['km'] as num?)?.toDouble(),
        fee: (m['fee'] as num?)?.toDouble() ?? 0,
      );
}

class CompanyTotals {
  final double? ngayCong, phiHocViec, luongCoBan, tangCa, phatTre, phiDichVu, phiCamTai, phiCho, phiBocXep, phiKiemDem, tongPhiDichVu, tongCong;
  const CompanyTotals({
    this.ngayCong,
    this.phiHocViec,
    this.luongCoBan,
    this.tangCa,
    this.phatTre,
    this.phiDichVu,
    this.phiCamTai,
    this.phiCho,
    this.phiBocXep,
    this.phiKiemDem,
    this.tongPhiDichVu,
    this.tongCong,
  });
  Map<String, Object?> toJson() => {
        'ngayCong': ngayCong,
        'phiHocViec': phiHocViec,
        'luongCoBan': luongCoBan,
        'tangCa': tangCa,
        'phatTre': phatTre,
        'phiDichVu': phiDichVu,
        'phiCamTai': phiCamTai,
        'phiCho': phiCho,
        'phiBocXep': phiBocXep,
        'phiKiemDem': phiKiemDem,
        'tongPhiDichVu': tongPhiDichVu,
        'tongCong': tongCong,
      };
  static CompanyTotals fromJson(Map m) => CompanyTotals(
        ngayCong: (m['ngayCong'] as num?)?.toDouble(),
        phiHocViec: (m['phiHocViec'] as num?)?.toDouble(),
        luongCoBan: (m['luongCoBan'] as num?)?.toDouble(),
        tangCa: (m['tangCa'] as num?)?.toDouble(),
        phatTre: (m['phatTre'] as num?)?.toDouble(),
        phiDichVu: (m['phiDichVu'] as num?)?.toDouble(),
        phiCamTai: (m['phiCamTai'] as num?)?.toDouble(),
        phiCho: (m['phiCho'] as num?)?.toDouble(),
        phiBocXep: (m['phiBocXep'] as num?)?.toDouble(),
        phiKiemDem: (m['phiKiemDem'] as num?)?.toDouble(),
        tongPhiDichVu: (m['tongPhiDichVu'] as num?)?.toDouble(),
        tongCong: (m['tongCong'] as num?)?.toDouble(),
      );
}

class CompanyReport {
  final List<CompanyTrip> trips;
  final CompanyTotals totals;
  final String? footer; // "1 - 89 / 89"
  final String? rawText;
  /// 'mdy' khi bảng ghi ngày Tháng/Ngày/Năm (bảng lương chốt).
  final String dateOrder;
  const CompanyReport({required this.trips, required this.totals, this.footer, this.rawText, this.dateOrder = ''});
}

class CheckTienSnapshot {
  int? id;
  final String month;
  final String email;
  final String checkedAt;
  final List<CompanyTrip> trips;
  final CompanyTotals totals;
  final double? matchPct;
  final int? khop, lech, thieu, chuaCo, soTripMoney, soTong;
  final double? ctyPhiDv, ctyTong;
  CheckTienSnapshot({
    this.id,
    required this.month,
    required this.email,
    required this.checkedAt,
    required this.trips,
    required this.totals,
    this.matchPct,
    this.khop,
    this.lech,
    this.thieu,
    this.chuaCo,
    this.soTripMoney,
    this.soTong,
    this.ctyPhiDv,
    this.ctyTong,
  });
  Map<String, Object?> toRow() => {
        'id': id,
        'month': month,
        'email': email,
        'checked_at': checkedAt,
        'trips_json': jsonEncode(trips.map((e) => e.toJson()).toList()),
        'totals_json': jsonEncode(totals.toJson()),
        'match_pct': matchPct,
        'khop': khop,
        'lech': lech,
        'thieu': thieu,
        'chua_co': chuaCo,
        'so_trip_money': soTripMoney,
        'cty_phi_dv': ctyPhiDv,
        'cty_tong': ctyTong,
        'so_tong': soTong,
      };
  static CheckTienSnapshot fromRow(Map m) {
    final trips = (jsonDecode('${m['trips_json'] ?? '[]'}') as List).map((e) => CompanyTrip.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    final totals = CompanyTotals.fromJson(Map<String, dynamic>.from(jsonDecode('${m['totals_json'] ?? '{}'}') as Map));
    return CheckTienSnapshot(
      id: m['id'] as int?,
      month: '${m['month']}',
      email: '${m['email']}',
      checkedAt: '${m['checked_at']}',
      trips: trips,
      totals: totals,
      matchPct: (m['match_pct'] as num?)?.toDouble(),
      khop: (m['khop'] as num?)?.toInt(),
      lech: (m['lech'] as num?)?.toInt(),
      thieu: (m['thieu'] as num?)?.toInt(),
      chuaCo: (m['chua_co'] as num?)?.toInt(),
      soTripMoney: (m['so_trip_money'] as num?)?.toInt(),
      soTong: (m['so_tong'] as num?)?.toInt(),
      ctyPhiDv: (m['cty_phi_dv'] as num?)?.toDouble(),
      ctyTong: (m['cty_tong'] as num?)?.toDouble(),
    );
  }
}
