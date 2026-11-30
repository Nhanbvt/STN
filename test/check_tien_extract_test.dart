import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_nhap/check_tien_extract.dart';

void main() {
  final month = DateTime(2026, 11);
  final fixture = jsonDecode(File('test/fixtures/company_nov2026.json').readAsStringSync()) as Map<String, dynamic>;

  test('parse số Việt và ngày công ty', () {
    expect(parseVnNumber('14.100.000'), 14100000);
    expect(parseVnNumber('312.345,67'), 312345.67);
    expect(parseVnNumber('75,80'), 75.80);
    expect(parseVnNumber('198.400'), 198400);
    expect(parseCompanyDate('01/11', month), '2026-11-01');
    expect(parseCompanyDate('29/11/2026', month), '2026-11-29');
  });

  test('parse bảng trip + tổng từ fixture tháng 11/2026', () {
    final body = fixture['body'] as String;
    final r = parseCompanyReport(body, month, footer: fixture['footer'] as String);
    expect(r.trips, hasLength(7));
    expect(r.trips.map((e) => e.code), containsAll(['LT9DMS7UZ5B7H', 'LT9DMHGNMTJMJ', 'LT9DMNWZSYCFE']));
    final x = r.trips.firstWhere((e) => e.code == 'LT9DMS7UZ5B7H');
    expect(x.date, '2026-11-01');
    expect(x.km, closeTo(75.80, 0.001));
    expect(x.feeRound, 198400);
    expect(r.totals.ngayCong, 27);
    expect(r.totals.luongCoBan, 4800000);
    expect(r.totals.tangCa, closeTo(312345.67, 0.001));
    expect(r.totals.phiDichVu, 14100000);
    expect(r.totals.phiCamTai, 0);
    expect(r.totals.tongPhiDichVu, 14100000);
    expect(r.totals.tongCong, 19212345);
    expect(footerTotal(r.footer, body), 89);
  });

  test('parseExtractResult đọc JSON có sẵn trips', () {
    final r = parseExtractResult(jsonEncode(fixture), month)!;
    expect(r.trips, hasLength(7));
    expect(r.totals.tongCong, 19212345);
  });

  test('footer lấy tổng lớn nhất, không lấy 1 - 1 / 1 của bảng tổng', () {
    expect(footerTotal('1 - 1 / 1', '1 - 89 / 89<>\n1 - 1 / 1<>'), 89);
    expect(footerTotal('1 - 89 / 89', ''), 89);
  });

  test('parse bảng tổng dạng cột (nhãn rồi mới tới số) như Looker mobile', () {
    const body = '''
Mã trip
LT9DMS7UZ5B7H
01/11
75,80
198.400 ₫
1 - 89 / 89
Tổng chi chi phí dịch vụ
Ngày công
Phí học việc
Lương cơ bản
Tăng ca
Phạt trễ
Phí dịch vụ
Phí cấm tải
Phí chờ (tuyến IR)
Phí bốc xếp
Phí kiểm đếm
Tổng phí dịch vụ
27
0
4.800.000 ₫
312.345,67
0
14.100.000
0
0
0
0
19.212.345
1 - 1 / 1
''';
    final t = parseCompanyTotals(body);
    expect(t.ngayCong, 27);
    expect(t.luongCoBan, 4800000);
    expect(t.tangCa, closeTo(312345.67, 0.001));
    expect(t.phiDichVu, 14100000);
    expect(t.phiCamTai, 0);
    expect(t.tongPhiDichVu, 19212345);
    expect(t.tongCong, 19212345);
  });

  test('parseExtractResult đọc trips thô (date 01/11, fee có ₫) và totals theo nhãn', () {
    final raw = jsonEncode({
      'body': 'x',
      'footer': {'text': '1 - 89 / 89'},
      'trips': [
        {'code': 'lt9dms7uz5b7h', 'date': '01/11', 'km': '75,80', 'fee': '198.400 ₫'},
      ],
      'totals': {
        'Ngày công': '27',
        'Phí dịch vụ': '14.100.000',
        'Tổng phí dịch vụ': '19.212.345',
      },
    });
    final r = parseExtractResult(raw, month)!;
    expect(r.trips, hasLength(1));
    expect(r.trips.single.code, 'LT9DMS7UZ5B7H');
    expect(r.trips.single.date, '2026-11-01');
    expect(r.trips.single.feeRound, 198400);
    expect(r.trips.single.km, closeTo(75.8, 0.001));
    expect(r.totals.ngayCong, 27);
    expect(r.totals.phiDichVu, 14100000);
    expect(r.totals.tongCong, 19212345);
    expect(footerTotal(r.footer, ''), 89);
  });

  test('mergeCompanyReports gom mã unique qua các lần cuộn', () {
    final a = parseCompanyReport('LT9DMS7UZ5B7H 01/11 75,80 198.400\n1 - 12 / 89', month, footer: '1 - 12 / 89');
    final b = parseCompanyReport('LT9DMHGNMTJMJ 29/11 60,12 176.640\n1 - 89 / 89', month, footer: '1 - 89 / 89');
    final m = mergeCompanyReports(a, b);
    expect(m.trips.map((e) => e.code), containsAll(['LT9DMS7UZ5B7H', 'LT9DMHGNMTJMJ']));
    expect(footerTotal(m.footer, ''), 89);
  });

  test('parseExtractResult đọc dump live 89 trip tháng 11/2026', () {
    final live = jsonDecode(File('test/fixtures/live_nov2026_extract.json').readAsStringSync()) as Map<String, dynamic>;
    final r = parseExtractResult(jsonEncode(live), month)!;
    expect(r.trips, hasLength(89));
    expect(footerTotal(r.footer, ''), 89);
    expect(r.totals.ngayCong, 27);
    expect(r.totals.luongCoBan, 4800000);
    expect(r.totals.tangCa, closeTo(312345.67, 0.001));
    expect(r.totals.phiDichVu, 14100000);
    expect(r.totals.tongCong, 19212345);
    expect(r.trips.map((e) => e.code), containsAll(['LT9DMS7UZ5B7H', 'LT9DMNWZSYCFE']));
    expect(r.trips.every((e) => e.fee > 0), isTrue);
  });
}
