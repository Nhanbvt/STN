import 'dart:convert';
import 'check_tien_models.dart';

/// Bỏ banner "Looker Studio nay có tên là Data Studio" và điền email nếu URL chưa lọc.
const kCheckTienPrepareJs = r'''
(function (email) {
  function txt(el) { return (el && (el.innerText || el.textContent) || "").replace(/\u00a0/g, " ").trim(); }
  function vis(el) {
    if (!el) return false;
    var r = el.getBoundingClientRect();
    var st = window.getComputedStyle(el);
    return r.width > 2 && r.height > 2 && st.visibility !== "hidden" && st.display !== "none";
  }
  var dismissed = 0, filled = 0;
  var nodes = document.querySelectorAll("button, [role=button], a, span, div");
  for (var i = 0; i < nodes.length; i++) {
    var t = txt(nodes[i]);
    if (/^(Đóng|Dong|Close|OK|Got it|Got It)$/i.test(t) && nodes[i].children.length < 3 && vis(nodes[i])) {
      try { nodes[i].click(); dismissed++; } catch (e) {}
    }
  }
  function setVal(el, v) {
    el.focus();
    var proto = el.tagName === "TEXTAREA" ? window.HTMLTextAreaElement.prototype : window.HTMLInputElement.prototype;
    var desc = Object.getOwnPropertyDescriptor(proto, "value");
    if (desc && desc.set) desc.set.call(el, v); else el.value = v;
    el.dispatchEvent(new Event("input", { bubbles: true }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
    ["keydown", "keypress", "keyup"].forEach(function (type) {
      el.dispatchEvent(new KeyboardEvent(type, { key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true }));
    });
  }
  function isEmailBox(el) {
    if (!vis(el)) return false;
    var typ = (el.type || "").toLowerCase();
    if (typ === "hidden" || typ === "checkbox" || typ === "radio" || typ === "button" || typ === "submit") return false;
    var ph = (el.placeholder || el.getAttribute("aria-label") || "").toLowerCase();
    var near = typ + " " + ph;
    var p = el;
    for (var k = 0; k < 6 && p; k++) { near += " " + txt(p); p = p.parentElement; }
    return typ === "email" || /email|e-mail|mail|thư|nhập giá trị/.test(near);
  }
  var inputs = document.querySelectorAll("input, textarea");
  var target = [];
  for (var n = 0; n < inputs.length; n++) if (isEmailBox(inputs[n])) target.push(inputs[n]);
  if (target.length === 0) {
    var els = document.querySelectorAll("div, span, button, label");
    for (var j = 0; j < els.length; j++) {
      if (/^Email$/i.test(txt(els[j])) && vis(els[j]) && els[j].children.length < 8) {
        try { els[j].click(); } catch (e) {}
      }
    }
  }
  for (var n2 = 0; n2 < target.length; n2++) {
    var el = target[n2];
    var cur = (el.value || "").trim().toLowerCase();
    if (cur !== String(email).trim().toLowerCase()) {
      setVal(el, email);
      filled++;
    }
  }
  return JSON.stringify({ dismissed: dismissed, filled: filled });
})
''';

String checkTienPrepareScript(String email) => '$kCheckTienPrepareJs(${jsonEncode(email.trim().toLowerCase())})';

/// JS chạy trong WebView: thu thập dòng trip đang hiện + chân trang + bảng tổng.
/// App gọi lặp và cuộn bảng cho đến khi số mã duy nhất = tổng ở chân trang (lấy footer lớn nhất, không lấy "1 - 1 / 1").
const kCheckTienExtractJs = r'''
(function () {
  function txt(el) { return (el && (el.innerText || el.textContent) || "").replace(/\u00a0/g, " ").trim(); }
  function all(root) { try { return Array.prototype.slice.call((root || document).querySelectorAll("*")); } catch (e) { return []; } }
  var body = txt(document.body);

  function considerFooter(t, best) {
    var m = String(t || "").match(/(\d+)\s*[-–]\s*(\d+)\s*\/\s*(\d+)/);
    if (!m) return best;
    var item = { start: +m[1], end: +m[2], total: +m[3], text: m[1] + " - " + m[2] + " / " + m[3] };
    if (!best || item.total > best.total) return item;
    return best;
  }
  var footer = null;
  var labels = document.querySelectorAll(".pageLabel, .pageControl");
  for (var i = 0; i < labels.length; i++) footer = considerFooter(txt(labels[i]), footer);
  if (!footer) {
    var els = all(document);
    for (var i2 = 0; i2 < els.length; i2++) {
      var t = txt(els[i2]);
      if (t.length < 40) footer = considerFooter(t, footer);
    }
  }

  var scroller = null;
  var els2 = all(document);
  for (var j = 0; j < els2.length; j++) {
    var el = els2[j];
    if (el.scrollHeight - el.clientHeight > 40 && /LT[0-9]/.test(txt(el))) {
      if (!scroller || el.scrollHeight > scroller.scrollHeight) scroller = el;
    }
  }

  var trips = [];
  var rows = document.querySelectorAll("div.row");
  for (var r = 0; r < rows.length; r++) {
    var cells = rows[r].querySelectorAll(".cell-value");
    if (!cells.length) cells = rows[r].querySelectorAll(".cell");
    var vals = [];
    for (var c = 0; c < cells.length; c++) {
      var v = txt(cells[c]);
      if (v) vals.push(v);
    }
    var code = null, date = "", km = "", fee = "";
    for (var k = 0; k < vals.length; k++) {
      var v2 = vals[k];
      if (/^LT[0-9][0-9A-Z]{10,}$/i.test(v2)) code = v2.toUpperCase();
      else if (/^\d{1,2}[/\-]\d{1,2}/.test(v2)) date = v2;
      else if (/^\d{1,3}(?:[.,]\d{1,3})+$/.test(v2) && !km) km = v2;
      else if (/\d/.test(v2) && (/\d{1,3}(?:\.\d{3})+/.test(v2) || /[₫đ]/.test(v2))) fee = v2;
    }
    if (code) trips.push({ code: code, date: date, km: km, fee: fee });
  }

  var totals = null;
  var wraps = document.querySelectorAll("table-wrapper, upgraded-table, .table");
  for (var w = 0; w < wraps.length; w++) {
    var tbl = wraps[w];
    if (!/Ngày công/.test(txt(tbl))) continue;
    var headers = [];
    var hs = tbl.querySelectorAll(".colName");
    if (!hs.length) hs = tbl.querySelectorAll(".headerCell");
    for (var h = 0; h < hs.length; h++) {
      var ht = txt(hs[h]);
      if (ht && headers.indexOf(ht) < 0) headers.push(ht);
    }
    var valsT = [];
    var dataRows = tbl.querySelectorAll(".tableBody .row, .centerColsContainer .row, .row");
    var row = null;
    for (var rr = 0; rr < dataRows.length; rr++) {
      if (dataRows[rr].querySelector && dataRows[rr].querySelector(".cell-value")) { row = dataRows[rr]; break; }
    }
    if (row) {
      var vs = row.querySelectorAll(".cell-value");
      for (var vv = 0; vv < vs.length; vv++) {
        var xt = txt(vs[vv]);
        if (xt) valsT.push(xt);
      }
    }
    if (headers.length && valsT.length) {
      if (valsT.length === headers.length * 2) {
        var slim = [];
        for (var s = 0; s < valsT.length; s += 2) slim.push(valsT[s]);
        valsT = slim;
      }
      totals = {};
      var n = Math.min(headers.length, valsT.length);
      for (var p = 0; p < n; p++) totals[headers[p]] = valsT[p];
      if (n > 0) break;
    }
  }

  var codes = [];
  var seen = {};
  for (var t0 = 0; t0 < trips.length; t0++) {
    var cd = trips[t0].code;
    if (!seen[cd]) { seen[cd] = 1; codes.push(cd); }
  }
  if (!codes.length) {
    var fromBody = body.match(/LT[0-9][0-9A-Z]{10,}/g) || [];
    for (var k3 = 0; k3 < fromBody.length; k3++) {
      var c2 = fromBody[k3].toUpperCase();
      if (!seen[c2]) { seen[c2] = 1; codes.push(c2); }
    }
  }

  return JSON.stringify({
    ready: /Mã trip|Phí trip|Phí dịch vụ|Ngày công/.test(body),
    emptyHint: /không có dữ liệu|no data|0\s*trip|không tìm thấy/i.test(body),
    footer: footer,
    body: body,
    codes: codes,
    trips: trips,
    totals: totals,
    scroll: scroller ? { top: scroller.scrollTop, h: scroller.scrollHeight, ch: scroller.clientHeight } : null,
    title: document.title || ""
  });
})()
''';

const kCheckTienScrollJs = r'''
(function () {
  var els = Array.prototype.slice.call(document.querySelectorAll("*"));
  var best = null;
  function txt(el) { return (el && (el.innerText || el.textContent) || ""); }
  for (var i = 0; i < els.length; i++) {
    var el = els[i];
    if (el.scrollHeight - el.clientHeight > 40 && /LT[0-9]/.test(txt(el))) {
      if (!best || el.scrollHeight > best.scrollHeight) best = el;
    }
  }
  if (!best) { window.scrollBy(0, 400); return "win"; }
  var before = best.scrollTop;
  best.scrollTop = Math.min(best.scrollTop + Math.max(best.clientHeight * 0.85, 120), best.scrollHeight);
  if (best.scrollTop === before) best.scrollTop = best.scrollHeight;
  return JSON.stringify({ top: best.scrollTop, h: best.scrollHeight, ch: best.clientHeight });
})()
''';

/// Parse số kiểu Việt: 16.209.920 hoặc 408.461,54 hoặc 75,80
double? parseVnNumber(String raw) {
  var s = raw.trim().replaceAll('\u00a0', ' ').replaceAll('₫', '').replaceAll('đ', '').replaceAll(' ', '');
  if (s.isEmpty || s == '—' || s == '-') return null;
  s = s.replaceAll(RegExp(r'[^0-9.,\-]'), '');
  if (s.isEmpty) return null;
  if (s.contains('.') && s.contains(',')) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (s.contains(',') && !s.contains('.')) {
    final parts = s.split(',');
    if (parts.length == 2 && parts[1].length <= 2) {
      s = '${parts[0]}.${parts[1]}';
    } else {
      s = s.replaceAll(',', '');
    }
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) {
    s = s.replaceAll('.', '');
  } else if (s.contains('.')) {
    final bits = s.split('.');
    if (bits.length > 2 || (bits.length == 2 && bits[1].length == 3 && bits[0].length <= 3)) {
      s = s.replaceAll('.', '');
    }
  }
  return double.tryParse(s);
}

/// dd/MM hoặc dd/MM/yyyy → yyyy-MM-dd (năm lấy từ tháng đang kiểm tra nếu thiếu).
String? parseCompanyDate(String raw, DateTime month) {
  final m = RegExp(r'(\d{1,2})[/\-](\d{1,2})(?:[/\-](\d{2,4}))?').firstMatch(raw.trim());
  if (m == null) return null;
  final d = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  var y = m.group(3) == null ? month.year : int.parse(m.group(3)!);
  if (y < 100) y += 2000;
  return '${y.toString().padLeft(4, '0')}-${mo.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
}

List<CompanyTrip> parseCompanyTripsFromText(String body, DateTime month) {
  final by = <String, CompanyTrip>{};
  final lineRe = RegExp(
    r'(LT[0-9][0-9A-Z]{10,})\s+(\d{1,2}[/\-]\d{1,2}(?:[/\-]\d{2,4})?)?(?:\s+(\d{1,3}(?:[.,]\d{1,3})*)\s*(?:km|KM)?)?\s+(\d{1,3}(?:\.\d{3})+|\d+(?:[.,]\d+)?)',
    caseSensitive: false,
  );
  for (final m in lineRe.allMatches(body)) {
    final code = m.group(1)!.toUpperCase();
    final date = parseCompanyDate(m.group(2) ?? '', month) ?? '${month.year}-${month.month.toString().padLeft(2, '0')}-01';
    final km = m.group(3) == null ? null : parseVnNumber(m.group(3)!);
    final fee = parseVnNumber(m.group(4)!) ?? 0;
    by[code] = CompanyTrip(code: code, date: date, km: km, fee: fee);
  }
  return by.values.toList();
}

CompanyTrip? companyTripFromExtract(Map m, DateTime month) {
  final code = '${m['code'] ?? ''}'.trim().toUpperCase();
  if (!RegExp(r'^LT[0-9][0-9A-Z]{10,}').hasMatch(code)) return null;
  final dateRaw = '${m['date'] ?? ''}';
  final date = parseCompanyDate(dateRaw, month) ?? (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dateRaw) ? dateRaw : '${month.year}-${month.month.toString().padLeft(2, '0')}-01');
  final km = m['km'] is num ? (m['km'] as num).toDouble() : parseVnNumber('${m['km'] ?? ''}');
  final fee = m['fee'] is num ? (m['fee'] as num).toDouble() : (parseVnNumber('${m['fee'] ?? ''}') ?? 0);
  return CompanyTrip(code: code, date: date, km: km, fee: fee);
}

double? _lookupLabel(Map m, List<String> labels, {bool excludeTongPrefix = false}) {
  String norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  for (final lab in labels) {
    final want = norm(lab);
    for (final e in m.entries) {
      final k = norm('${e.key}');
      if (excludeTongPrefix && k.startsWith('tổng ')) continue;
      if (k == want || k.startsWith(want)) {
        final n = e.value is num ? (e.value as num).toDouble() : parseVnNumber('${e.value}');
        if (n != null) return n;
      }
    }
  }
  return null;
}

CompanyTotals totalsFromLabelMap(Map m) {
  final phiDv = _lookupLabel(m, ['Phí dịch vụ'], excludeTongPrefix: true);
  final tongPhi = _lookupLabel(m, ['Tổng phí dịch vụ', 'Tổng cộng']);
  final tong = _lookupLabel(m, ['Tổng cộng']) ?? tongPhi;
  return CompanyTotals(
    ngayCong: _lookupLabel(m, ['Ngày công']),
    phiHocViec: _lookupLabel(m, ['Phí học việc']),
    luongCoBan: _lookupLabel(m, ['Lương cơ bản']),
    tangCa: _lookupLabel(m, ['Tăng ca']),
    phatTre: _lookupLabel(m, ['Phạt trễ']),
    phiDichVu: phiDv,
    phiCamTai: _lookupLabel(m, ['Phí cấm tải (nằm tải)', 'Phí cấm tải', 'Phí nằm tải']),
    phiCho: _lookupLabel(m, ['Phí chờ (tuyến IR)', 'Phí chờ']),
    phiBocXep: _lookupLabel(m, ['Phí bốc xếp']),
    phiKiemDem: _lookupLabel(m, ['Phí kiểm đếm']),
    tongPhiDichVu: tongPhi ?? phiDv,
    tongCong: tong,
  );
}

bool totalsHasValues(CompanyTotals t) =>
    t.ngayCong != null || t.phiDichVu != null || t.tongCong != null || t.luongCoBan != null || t.tongPhiDichVu != null;

CompanyTotals preferTotals(CompanyTotals a, CompanyTotals b) => totalsHasValues(a) ? a : b;

double? _numAfterLabel(String body, String label, {bool allowTong = false}) {
  final escaped = RegExp.escape(label);
  final re = RegExp(
    escaped + r'[ \t]*[:\-]?[ \t]*([0-9]{1,3}(?:\.[0-9]{3})+(?:,[0-9]+)?|[0-9]+(?:[.,][0-9]+)?|[0-9]+)',
    caseSensitive: false,
  );
  for (final m in re.allMatches(body)) {
    if (!allowTong) {
      final prefix = body.substring(m.start > 8 ? m.start - 8 : 0, m.start);
      if (RegExp(r'[Tt]ổng\s*$').hasMatch(prefix)) continue;
    }
    final n = parseVnNumber(m.group(1)!);
    if (n != null) return n;
  }
  return null;
}

/// Layout cột (nhãn xong rồi mới tới dãy số), gặp trên Looker mobile.
CompanyTotals? parseTransposedTotals(String body) {
  final labels = <String, String>{
    'Ngày công': 'ngayCong',
    'Phí học việc': 'phiHocViec',
    'Lương cơ bản': 'luongCoBan',
    'Tăng ca': 'tangCa',
    'Phạt trễ': 'phatTre',
    'Phí dịch vụ': 'phiDichVu',
    'Phí cấm tải': 'phiCamTai',
    'Phí cấm tải (nằm tải)': 'phiCamTai',
    'Phí nằm tải': 'phiCamTai',
    'Phí chờ (tuyến IR)': 'phiCho',
    'Phí chờ': 'phiCho',
    'Phí bốc xếp': 'phiBocXep',
    'Phí kiểm đếm': 'phiKiemDem',
    'Tổng phí dịch vụ': 'tongPhiDichVu',
    'Tổng cộng': 'tongCong',
  };
  final found = <String>[];
  final seen = <String>{};
  final re = RegExp(r'^(Ngày công|Phí học việc|Lương cơ bản|Tăng ca|Phạt trễ|Tổng phí dịch vụ|Tổng cộng|Phí dịch vụ|Phí cấm tải(?: \(nằm tải\))?|Phí nằm tải|Phí chờ(?: \(tuyến IR\))?|Phí bốc xếp|Phí kiểm đếm)\s*$', caseSensitive: false, multiLine: true);
  for (final m in re.allMatches(body)) {
    final lab = m.group(1)!;
    // skip if already have Phí dịch vụ and this is the same short label inside Tổng
    final key = labels[lab] ?? labels.entries.firstWhere((e) => e.key.toLowerCase() == lab.toLowerCase(), orElse: () => const MapEntry('', '')).value;
    if (key.isEmpty) continue;
    if (seen.contains(key) && key != 'phiCamTai' && key != 'phiCho') continue;
    seen.add(key);
    found.add(lab);
  }
  if (found.length < 5) return null;
  final lastLab = found.last;
  final idx = body.lastIndexOf(lastLab);
  if (idx < 0) return null;
  final after = body.substring(idx + lastLab.length);
  final cut = after.split(RegExp(r'\d+\s*[-–]\s*\d+\s*/\s*\d+')).first;
  final immediate = RegExp(r'^[ \t]*[:\-]?[ \t]*[0-9]').hasMatch(after);
  final nums = <double>[];
  for (final line in cut.split(RegExp(r'[\n\r]+'))) {
    final n = parseVnNumber(line);
    if (n != null) nums.add(n);
  }
  if (nums.length < found.length) return null;
  if (immediate) return null; // inline "Label 123" already handled
  // transposed: many labels then many numbers. If inline each label has its own number, nums often equals found too...
  // Detect transposed when labels appear as a consecutive block without numbers between them.
  final firstIdx = body.indexOf(found.first);
  final block = body.substring(firstIdx, idx + lastLab.length);
  if (RegExp(r'\d').hasMatch(block.replaceAll(RegExp(r'1\s*[-–]\s*\d+\s*/\s*\d+'), ''))) {
    // digits inside the label block (except footer) → not a clean transposed header row
    // still allow if there are almost no digits
    final digits = RegExp(r'\d').allMatches(block).length;
    if (digits > 4) return null;
  }
  final map = <String, double>{};
  for (var i = 0; i < found.length && i < nums.length; i++) {
    map[labels[found[i]] ?? found[i]] = nums[i];
  }
  if (map['ngayCong'] == null && map['phiDichVu'] == null) return null;
  return CompanyTotals(
    ngayCong: map['ngayCong'],
    phiHocViec: map['phiHocViec'],
    luongCoBan: map['luongCoBan'],
    tangCa: map['tangCa'],
    phatTre: map['phatTre'],
    phiDichVu: map['phiDichVu'],
    phiCamTai: map['phiCamTai'],
    phiCho: map['phiCho'],
    phiBocXep: map['phiBocXep'],
    phiKiemDem: map['phiKiemDem'],
    tongPhiDichVu: map['tongPhiDichVu'] ?? map['tongCong'] ?? map['phiDichVu'],
    tongCong: map['tongCong'] ?? map['tongPhiDichVu'],
  );
}

CompanyTotals parseCompanyTotals(String body) {
  double? first(List<String> labels, {bool allowTong = false}) {
    for (final l in labels) {
      final n = _numAfterLabel(body, l, allowTong: allowTong);
      if (n != null) return n;
    }
    return null;
  }

  final transposed = parseTransposedTotals(body);
  final phiDv = first(['Phí dịch vụ']);
  final tongPhi = first(['Tổng phí dịch vụ'], allowTong: true);
  final tong = first(['Tổng cộng'], allowTong: true);
  var t = CompanyTotals(
    ngayCong: first(['Ngày công']),
    phiHocViec: first(['Phí học việc']),
    luongCoBan: first(['Lương cơ bản']),
    tangCa: first(['Tăng ca']),
    phatTre: first(['Phạt trễ']),
    phiDichVu: phiDv,
    phiCamTai: first(['Phí cấm tải (nằm tải)', 'Phí cấm tải', 'Phí nằm tải']),
    phiCho: first(['Phí chờ (tuyến IR)', 'Phí chờ']),
    phiBocXep: first(['Phí bốc xếp']),
    phiKiemDem: first(['Phí kiểm đếm']),
    tongPhiDichVu: tongPhi ?? phiDv,
    tongCong: tong ?? tongPhi,
  );
  if (!totalsHasValues(t) && transposed != null) return transposed;
  if (t.ngayCong == null && transposed?.ngayCong != null) {
    // mixed: fill gaps from transposed
    return CompanyTotals(
      ngayCong: t.ngayCong ?? transposed!.ngayCong,
      phiHocViec: t.phiHocViec ?? transposed!.phiHocViec,
      luongCoBan: t.luongCoBan ?? transposed!.luongCoBan,
      tangCa: t.tangCa ?? transposed!.tangCa,
      phatTre: t.phatTre ?? transposed!.phatTre,
      phiDichVu: t.phiDichVu ?? transposed!.phiDichVu,
      phiCamTai: t.phiCamTai ?? transposed!.phiCamTai,
      phiCho: t.phiCho ?? transposed!.phiCho,
      phiBocXep: t.phiBocXep ?? transposed!.phiBocXep,
      phiKiemDem: t.phiKiemDem ?? transposed!.phiKiemDem,
      tongPhiDichVu: t.tongPhiDichVu ?? transposed!.tongPhiDichVu,
      tongCong: t.tongCong ?? transposed!.tongCong,
    );
  }
  return t;
}

CompanyReport parseCompanyReport(String body, DateTime month, {String? footer}) {
  final trips = parseCompanyTripsFromText(body, month);
  return CompanyReport(trips: trips, totals: parseCompanyTotals(body), footer: footer, rawText: body);
}

CompanyReport mergeCompanyReports(CompanyReport acc, CompanyReport next) {
  final by = {for (final t in acc.trips) t.codeUp: t};
  for (final t in next.trips) {
    if (t.codeUp.isNotEmpty) by[t.codeUp] = t;
  }
  final footer = () {
    final a = footerTotal(acc.footer, acc.rawText ?? '');
    final b = footerTotal(next.footer, next.rawText ?? '');
    if (b != null && (a == null || b >= a)) return next.footer ?? acc.footer;
    return acc.footer ?? next.footer;
  }();
  return CompanyReport(
    trips: by.values.toList(),
    totals: preferTotals(next.totals, acc.totals),
    footer: footer,
    rawText: (next.rawText != null && (next.rawText!.length >= (acc.rawText?.length ?? 0))) ? next.rawText : acc.rawText,
  );
}

CompanyReport? parseExtractResult(String jsonOrText, DateTime month) {
  final s = jsonOrText.trim();
  if (s.startsWith('{')) {
    try {
      final m = jsonDecode(s) as Map<String, dynamic>;
      CompanyTotals totals;
      if (m['totals'] is Map) {
        final raw = Map<String, dynamic>.from(m['totals'] as Map);
        final hasEn = raw.keys.any((k) => ['ngayCong', 'phiDichVu', 'tongCong', 'tongPhiDichVu'].contains(k.toString()));
        totals = hasEn ? CompanyTotals.fromJson(raw) : totalsFromLabelMap(raw);
        if (!totalsHasValues(totals)) totals = parseCompanyTotals('${m['body'] ?? ''}');
      } else {
        totals = parseCompanyTotals('${m['body'] ?? ''}');
      }
      final trips = <CompanyTrip>[];
      if (m['trips'] is List) {
        for (final e in (m['trips'] as List)) {
          if (e is Map) {
            final t = companyTripFromExtract(Map<String, dynamic>.from(e), month);
            if (t != null) trips.add(t);
          }
        }
      }
      if (trips.isEmpty) trips.addAll(parseCompanyTripsFromText('${m['body'] ?? s}', month));
      final footer = m['footer'] is Map ? '${(m['footer'] as Map)['text'] ?? ''}' : m['footer']?.toString();
      return CompanyReport(trips: trips, totals: totals, footer: footer, rawText: '${m['body'] ?? ''}');
    } catch (_) {
      return parseCompanyReport(s, month);
    }
  }
  return parseCompanyReport(s, month);
}

int? footerTotal(String? footer, String body) {
  int? best;
  for (final m in RegExp(r'(\d+)\s*[-–]\s*(\d+)\s*/\s*(\d+)').allMatches('${footer ?? ''} $body')) {
    final n = int.parse(m.group(3)!);
    if (best == null || n > best) best = n;
  }
  return best;
}
