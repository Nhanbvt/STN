import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_nhap/check_tien_url.dart';

void main() {
  test('URL tháng 11/2026 + mail khớp bản đã bắt', () {
    final u = checkTienReportUrl(month: DateTime(2026, 11, 1), email: 'taixe.demo@gmail.com');
    const want = 'params=%7B%22df14%22:%22include%25EE%2580%25800%25EE%2580%2580IN%25EE%2580%258020261101000000%22,%22df16%22:%22include%25EE%2580%25800%25EE%2580%2580EQ%25EE%2580%2580taixe.demo%2540gmail.com%22%7D';
    expect(u, contains(want));
    expect(u, startsWith('https://datastudio.google.com/u/0/reporting/3d334c36-f6fd-4779-8d71-f6557f7ad0f4/page/n3SLF?'));
  });

  test('email viết thường; link dán lấy reporting/page', () {
    final u = checkTienReportUrl(month: DateTime(2026, 11), email: '  TaiXe.Demo@Gmail.com  ');
    expect(u, contains('taixe.demo%2540gmail.com'));
    expect(u, isNot(contains('BuiNhan')));
    final base = normalizeReportBase('https://lookerstudio.google.com/u/0/reporting/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/page/AbC?params=x');
    expect(base, 'https://lookerstudio.google.com/u/0/reporting/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/page/AbC');
  });
}
