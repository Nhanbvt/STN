import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_nhap/check_tien_extract.dart';
import 'package:so_thu_nhap/check_tien_models.dart';
import 'package:so_thu_nhap/check_tien_url.dart';

// Dữ liệu giả, không dùng mã chuyến/email thật.
void main() {
  const chot = 'https://datastudio.google.com/embed/u/0/reporting/95430828-d5af-4437-9ad8-77419c11c17e/page/n3SLF';

  group('link bảng lương chốt', () {
    test('nhận loại bảng theo id', () {
      expect(reportKindOf('$chot?params=%7B%7D'), CheckTienReportKind.chot);
      expect(reportKindOf(kCheckTienDefaultReportBase), CheckTienReportKind.live);
    });
    test('giữ embed, bỏ params có email người khác', () {
      final n = normalizeReportBase('$chot?params=%7B%22df21%22:%22include%25EE%2580%25800%25EE%2580%2580EQ%25EE%2580%2580khac%2540example.com%22%7D');
      expect(n, chot);
      expect(n.contains('khac'), isFalse);
    });
    test('lọc df10 theo email trong app (viết thường)', () {
      final u = checkTienReportUrl(month: DateTime(2026, 11), email: 'Tai.Xe@Example.com', reportBase: chot);
      expect(u.startsWith('$chot?params='), isTrue);
      expect(u, contains('df10'));
      expect(u, contains('tai.xe%2540example.com'));
      expect(u.contains('df14'), isFalse);
      expect(u.contains('df21'), isFalse);
    });
    test('bảng cũ vẫn lọc df14 + df16', () {
      final u = checkTienReportUrl(month: DateTime(2026, 11), email: 'a@example.com');
      expect(u, contains('df14'));
      expect(u, contains('df16'));
    });
  });

  test('số kiểu en-US và kiểu Việt', () {
    expect(parseVnNumber('26,472,273.85'), closeTo(26472273.85, 0.001));
    expect(parseVnNumber('176,640'), 176640);
    expect(parseVnNumber('408.461,54'), closeTo(408461.54, 0.001));
    expect(parseVnNumber('176.640 ₫'), 176640);
    expect(parseVnNumber('67,53'), closeTo(67.53, 0.001));
  });

  group('ngày', () {
    test('Tháng/Ngày/Năm', () {
      expect(parseCompanyDate('09/15/2026', DateTime(2026, 11), mdy: true), '2026-09-15');
      expect(parseCompanyDate('04/11', DateTime(2026, 11)), '2026-11-04');
      expect(parseCompanyDate('13/01/2026', DateTime(2026, 1), mdy: true), isNull);
    });
    test('ISO từ dữ liệu mạng', () {
      expect(parseCompanyDate('2026-09-01', DateTime(2026, 11)), '2026-09-01');
      expect(parseCompanyDate('2026-09-01', DateTime(2026, 11), mdy: true), '2026-09-01');
    });
    test('đoán thứ tự ngày', () {
      expect(guessMdy(['09/01/2026', '09/15/2026']), isTrue);
      expect(guessMdy(['15/09/2026', '01/09/2026']), isFalse);
      expect(guessMdy(['09/01/2026']), isFalse);
    });
  });

  test('tháng của dữ liệu', () {
    final trips = [
      const CompanyTrip(code: 'LT0AAAAAAAAAA1', date: '2026-09-01', fee: 1),
      const CompanyTrip(code: 'LT0AAAAAAAAAA2', date: '2026-09-30', fee: 1),
      const CompanyTrip(code: 'LT0AAAAAAAAAA3', date: '2026-10-01', fee: 1),
    ];
    expect(reportDataMonth(trips), '2026-09');
    expect(reportDataMonth(const []), isNull);
  });

  test('cuộn tới đáy', () {
    expect(scrollAtBottom('{"top":600,"h":1000,"ch":400}'), isTrue);
    expect(scrollAtBottom('{"top":100,"h":1000,"ch":400}'), isFalse);
    expect(scrollAtBottom('win'), isFalse);
  });

  test('bảng tổng lương chốt', () {
    final t = totalsFromLabelMap({
      'Tổng phí học việc': '20,151,040', 'Tổng số chuyến': '110', 'Tổng phí chuyến đi': '0', 'Tổng phí bốc xếp': '0',
      'Phí học việc': '20,151,040', 'Phí chuyến không có trên hệ thống': '0', 'Lương cơ bản': '0', 'Tổng thu nhập': '26,472,273.85',
    });
    expect(t.phiDichVu, 20151040);
    expect(t.tongCong, closeTo(26472273.85, 0.001));
  });

  test('đọc kết quả có dòng từ dữ liệu mạng (số, ngày ISO) + dòng trên trang', () {
    final raw = jsonEncode({
      'body': 'Ngày khởi hành ( Tháng/Ngày/Năm) Mã chuyến Số km Phí chuyến',
      'dateOrder': 'mdy',
      'footer': {'text': '1 - 2 / 2'},
      'trips': [
        {'code': 'LT0AAAAAAAAAA1', 'date': '09/15/2026', 'km': '66', 'fee': '176,640'},
        {'code': 'LT0AAAAAAAAAA2', 'date': '2026-09-03', 'km': 32.5, 'fee': 113920},
      ],
      'totals': null,
    });
    final r = parseExtractResult(raw, DateTime(2026, 11))!;
    expect(r.trips.length, 2);
    expect(r.trips[0].date, '2026-09-15');
    expect(r.trips[0].fee, 176640);
    expect(r.trips[0].km, 66);
    expect(r.trips[1].date, '2026-09-03');
    expect(r.trips[1].fee, 113920);
    expect(r.dateOrder, 'mdy');
    expect(footerTotal(r.footer, ''), 2);
  });

  test('JS vá mạng chỉ sửa truy vấn bảng < 1000 dòng', () {
    expect(kCheckTienNetPatchJs, contains('simple-table'));
    expect(kCheckTienNetPatchJs, contains('rowsCount < 1000'));
    expect(kCheckTienExtractJs, contains('__stnNet'));
  });
}
