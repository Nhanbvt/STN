/// Báo cáo mặc định: Bảng tra cứu Phí dịch vụ SPX (tháng đang chạy, lọc theo tháng).
const kCheckTienDefaultReportBase =
    'https://datastudio.google.com/u/0/reporting/3d334c36-f6fd-4779-8d71-f6557f7ad0f4/page/n3SLF';

/// Bảng tra cứu Phí dịch vụ SPX - Miền Nam: lương ĐÃ CHỐT kỳ trước (cập nhật ngày 8), không có bộ lọc tháng.
const kCheckTienChotReportId = '95430828-d5af-4437-9ad8-77419c11c17e';

const _sep = '%EE%80%80'; // U+E000 đã mã hoá, nằm trong JSON rồi encode lần nữa

final _reportRe = RegExp(r'https?://(?:datastudio|lookerstudio)\.google\.com/([^?\s]*)/reporting/([0-9a-fA-F-]{8,})/page/([^/?#\s]+)');

/// Loại báo cáo theo id trong link.
enum CheckTienReportKind { live, chot }

CheckTienReportKind reportKindOf(String raw) {
  final m = _reportRe.firstMatch(raw.trim());
  final id = (m?.group(2) ?? '').toLowerCase();
  return id == kCheckTienChotReportId ? CheckTienReportKind.chot : CheckTienReportKind.live;
}

/// Chuẩn hoá link anh dán: lấy base (host/[embed/]u/0/reporting/id/page), bỏ params tạm (email người khác trong link cũng bỏ).
/// Trả về link mặc định nếu không nhận ra dạng Looker/Data Studio.
String normalizeReportBase(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return kCheckTienDefaultReportBase;
  final m = _reportRe.firstMatch(s);
  if (m == null) {
    // Giữ nguyên origin+path, cắt query.
    final q = s.split('?').first.split('#').first.trim();
    return q.isEmpty ? kCheckTienDefaultReportBase : q;
  }
  final host = s.contains('lookerstudio.google.com') ? 'lookerstudio.google.com' : 'datastudio.google.com';
  final embed = m.group(1)!.split('/').contains('embed') ? 'embed/' : '';
  return 'https://$host/${embed}u/0/reporting/${m.group(2)}/page/${m.group(3)}';
}

/// Encode JSON params giống URL đã bắt: giữ dấu : và ,, encode { } " %.
String encodeLookerParamsJson(String json) => json.replaceAll('%', '%25').replaceAll('"', '%22').replaceAll('{', '%7B').replaceAll('}', '%7D');

String lookerMonthValue(DateTime month) =>
    '${month.year}${month.month.toString().padLeft(2, '0')}01000000';

/// URL đầy đủ. Bảng tháng đang chạy: lọc tháng (df14) và email (df16).
/// Bảng lương chốt: chỉ lọc email (df10), không có tháng — tháng lấy từ dữ liệu.
String checkTienReportUrl({required DateTime month, required String email, String reportBase = kCheckTienDefaultReportBase}) {
  final base = normalizeReportBase(reportBase);
  final mail = email.trim().toLowerCase().replaceAll('@', '%40');
  if (reportKindOf(base) == CheckTienReportKind.chot) {
    final df10 = 'include${_sep}0${_sep}EQ$_sep$mail';
    return '$base?params=${encodeLookerParamsJson('{"df10":"$df10"}')}';
  }
  final ymd = lookerMonthValue(month);
  final df14 = 'include${_sep}0${_sep}IN$_sep$ymd';
  final df16 = 'include${_sep}0${_sep}EQ$_sep$mail';
  final json = '{"df14":"$df14","df16":"$df16"}';
  return '$base?params=${encodeLookerParamsJson(json)}';
}
