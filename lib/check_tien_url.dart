
/// Báo cáo mặc định: Bảng tra cứu Phí dịch vụ SPX.
const kCheckTienDefaultReportBase =
    'https://datastudio.google.com/u/0/reporting/3d334c36-f6fd-4779-8d71-f6557f7ad0f4/page/n3SLF';

const _sep = '%EE%80%80'; // U+E000 đã mã hoá, nằm trong JSON rồi encode lần nữa

final _reportRe = RegExp(r'https?://(?:datastudio|lookerstudio)\.google\.com/[^?\s]*/reporting/([0-9a-fA-F-]{8,})/page/([^/?#\s]+)');

/// Chuẩn hoá link anh dán: lấy base (host/reporting/id/page), bỏ params tạm.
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
  return 'https://$host/u/0/reporting/${m.group(1)}/page/${m.group(2)}';
}

/// Encode JSON params giống URL đã bắt: giữ dấu : và ,, encode { } " %.
String encodeLookerParamsJson(String json) => json.replaceAll('%', '%25').replaceAll('"', '%22').replaceAll('{', '%7B').replaceAll('}', '%7D');

String lookerMonthValue(DateTime month) =>
    '${month.year}${month.month.toString().padLeft(2, '0')}01000000';

/// URL đầy đủ với bộ lọc tháng (df14) và email (df16, viết thường).
String checkTienReportUrl({required DateTime month, required String email, String reportBase = kCheckTienDefaultReportBase}) {
  final base = normalizeReportBase(reportBase);
  final mail = email.trim().toLowerCase().replaceAll('@', '%40');
  final ymd = lookerMonthValue(month);
  final df14 = 'include${_sep}0${_sep}IN$_sep$ymd';
  final df16 = 'include${_sep}0${_sep}EQ$_sep$mail';
  final json = '{"df14":"$df14","df16":"$df16"}';
  return '$base?params=${encodeLookerParamsJson(json)}';
}
