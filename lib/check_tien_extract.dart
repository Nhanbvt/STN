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

/// Bảng Looker chia trang phía máy chủ và sắp theo cột không duy nhất → trang 2 có thể lặp dòng trang 1 và sót dòng khác.
/// Vá XHR/fetch trong trang: truy vấn bảng xin từ dòng 1, tối đa 1000 dòng; đọc thẳng dòng chuyến từ JSON trả về vào window.__stnNet.
/// Chạy lặp được (chỉ vá một lần mỗi trang).
const kCheckTienNetPatchJs = r'''
(function () {
  if (window.__stnPg) return "ok";
  window.__stnPg = 1;
  window.__stnNet = window.__stnNet || { byCode: {}, total: 0 };
  // Chỉ sửa truy vấn bảng (simple-table) đang xin < 1000 dòng; ô lọc email và bảng cũ (đã 1000 dòng) giữ nguyên.
  function fixBody(b) {
    if (typeof b !== "string" || b.indexOf("paginateInfo") < 0 || b.indexOf("simple-table") < 0) return b;
    try {
      var j = JSON.parse(b), changed = false, reqs = j.dataRequest || [];
      for (var i = 0; i < reqs.length; i++) {
        var rc = reqs[i].requestContext && reqs[i].requestContext.reportContext;
        var pg = reqs[i].datasetSpec && reqs[i].datasetSpec.paginateInfo;
        if (rc && rc.displayType === "simple-table" && pg && +pg.rowsCount < 1000) {
          pg.startRow = 1; pg.rowsCount = 1000; changed = true;
        }
      }
      return changed ? JSON.stringify(j) : b;
    } catch (e) { return b; }
  }
  function colValues(col) {
    for (var k in col) {
      if (/Column$/.test(k) && col[k] && col[k].values) return { kind: k, values: col[k].values, nulls: col.nullIndex || [] };
    }
    return null;
  }
  function eat(text) {
    try {
      var t = String(text || "");
      var i = t.indexOf("{");
      if (i < 0 || t.indexOf("tableDataset") < 0) return;
      var j = JSON.parse(t.slice(i));
      var resps = j.dataResponse || [];
      for (var a = 0; a < resps.length; a++) {
        var subs = resps[a].dataSubset || [];
        for (var b = 0; b < subs.length; b++) {
          var ds = subs[b].dataset && subs[b].dataset.tableDataset;
          if (!ds || !ds.column) continue;
          var cols = [], n = 0;
          for (var c = 0; c < ds.column.length; c++) {
            var cv = colValues(ds.column[c]);
            if (!cv) { cols.push(null); continue; }
            var full = [], k2 = 0, nullSet = {};
            for (var q = 0; q < cv.nulls.length; q++) nullSet[cv.nulls[q]] = 1;
            var len = cv.values.length + cv.nulls.length;
            for (var r = 0; r < len; r++) full.push(nullSet[r] ? null : cv.values[k2++]);
            cv.full = full;
            cols.push(cv);
            if (len > n) n = len;
          }
          var codeCol = -1, dateCol = -1, nums = [];
          for (var c2 = 0; c2 < cols.length; c2++) {
            var cc = cols[c2];
            if (!cc) continue;
            var sample = null;
            for (var r2 = 0; r2 < cc.full.length && sample === null; r2++) if (cc.full[r2] !== null && cc.full[r2] !== "") sample = cc.full[r2];
            if (codeCol < 0 && /^LT[0-9][0-9A-Z]{10,}$/i.test(String(sample))) codeCol = c2;
            else if (dateCol < 0 && (/date/i.test(cc.kind) || /^\d{4}-\d{2}-\d{2}$/.test(String(sample)))) dateCol = c2;
            else if (sample !== null && isFinite(Number(sample))) nums.push(c2);
          }
          if (codeCol < 0 || !nums.length) continue;
          // km = cột số đầu. Tiền = cột số có tổng lớn nhất (bỏ cột km): bảng có thêm cột "0,00 đ" (phụ phí) và cột đếm "1" sau cột tiền.
          var kmCol = nums.length >= 2 ? nums[0] : -1, feeCol = nums[nums.length - 1], bestSum = -1;
          for (var ni = 0; ni < nums.length; ni++) {
            if (nums[ni] === kmCol) continue;
            var colSum = 0, fv = cols[nums[ni]].full;
            for (var rs = 0; rs < fv.length; rs++) { var nv = Number(fv[rs]); if (isFinite(nv)) colSum += Math.abs(nv); }
            if (colSum > bestSum) { bestSum = colSum; feeCol = nums[ni]; }
          }
          var by = window.__stnNet.byCode;
          for (var r3 = 0; r3 < n; r3++) {
            var code = cols[codeCol].full[r3];
            if (!code) continue;
            code = String(code).toUpperCase();
            var fee = Number(cols[feeCol].full[r3]);
            by[code] = {
              code: code,
              date: dateCol >= 0 && cols[dateCol].full[r3] ? String(cols[dateCol].full[r3]) : "",
              km: kmCol >= 0 && cols[kmCol].full[r3] !== null ? Math.round(Number(cols[kmCol].full[r3]) * 100) / 100 : null,
              fee: isFinite(fee) ? fee : 0
            };
          }
          var tc = +ds.totalCount || 0;
          if (tc > window.__stnNet.total) window.__stnNet.total = tc;
        }
      }
    } catch (e) {}
  }
  try {
    var os = XMLHttpRequest.prototype.send;
    XMLHttpRequest.prototype.send = function (b) {
      var x = this;
      try { x.addEventListener("load", function () { try { eat(x.responseText); } catch (e) {} }); } catch (e) {}
      return os.call(this, fixBody(b));
    };
  } catch (e) {}
  try {
    if (window.fetch) {
      var of = window.fetch;
      window.fetch = function (u, o) {
        if (o && typeof o.body === "string") o = Object.assign({}, o, { body: fixBody(o.body) });
        var pr = of.call(this, u, o);
        try { pr.then(function (res) { try { res.clone().text().then(eat, function () {}); } catch (e) {} }, function () {}); } catch (e) {}
        return pr;
      };
    }
  } catch (e) {}
  return "patched";
})()
''';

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
    // Số còn lại theo thứ tự cột: km trước, phí sau. Bảng cũ: "67,53" / "176.640 ₫"; bảng lương chốt: "66" / "176,640".
    var nums = [];
    for (var k = 0; k < vals.length; k++) {
      var v2 = vals[k];
      if (/^LT[0-9][0-9A-Z]{10,}$/i.test(v2)) code = v2.toUpperCase();
      else if (/^\d{1,2}[/\-]\d{1,2}/.test(v2)) date = v2;
      else if (/[₫đ]/.test(v2) && /\d/.test(v2)) fee = v2;
      else if (/^-?[\d.,]+$/.test(v2)) nums.push(v2);
    }
    if (fee) { if (nums.length) km = nums[0]; }
    else if (nums.length >= 2) { km = nums[0]; fee = nums[nums.length - 1]; }
    else if (nums.length === 1) {
      if (/^\d{1,3}(?:[.,]\d{3})+$/.test(nums[0])) fee = nums[0]; else km = nums[0];
    }
    if (code) trips.push({ code: code, date: date, km: km, fee: fee });
  }

  // Dòng đọc thẳng từ dữ liệu mạng (kCheckTienNetPatchJs): đủ cả bảng dù trang hiển thị chỉ 100 dòng.
  var net = window.__stnNet;
  if (net && net.byCode) {
    var nk = Object.keys(net.byCode);
    for (var ni = 0; ni < nk.length; ni++) trips.push(net.byCode[nk[ni]]);
    if (net.total && nk.length >= net.total) footer = considerFooter("1 - " + net.total + " / " + net.total, footer);
  }

  var totals = null;
  var wraps = document.querySelectorAll("table-wrapper, upgraded-table, .table");
  for (var w = 0; w < wraps.length; w++) {
    var tbl = wraps[w];
    if (!/Ngày công|Tổng thu nhập/.test(txt(tbl))) continue;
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
    ready: /Mã trip|Mã chuyến|Phí trip|Phí dịch vụ|Ngày công/.test(body),
    // Bảng lương chốt ghi ngày kiểu Tháng/Ngày/Năm.
    dateOrder: /Tháng\s*\/\s*Ngày\s*\/\s*Năm/i.test(body) ? "mdy" : "",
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

/// Sang trang sau của bảng chuyến (bảng lương chốt chia 100 dòng/trang). Chọn thanh trang có tổng lớn nhất.
const kCheckTienNextPageJs = r'''
(function () {
  function txt(el) { return (el && (el.innerText || el.textContent) || "").replace(/\u00a0/g, " ").trim(); }
  var ctls = document.querySelectorAll(".pageControl");
  var best = null, bestTotal = -1, bestEnd = 0;
  for (var i = 0; i < ctls.length; i++) {
    var m = txt(ctls[i]).match(/(\d+)\s*[-–]\s*(\d+)\s*\/\s*(\d+)/);
    if (m && +m[3] > bestTotal) { best = ctls[i]; bestTotal = +m[3]; bestEnd = +m[2]; }
  }
  if (!best || bestEnd >= bestTotal) return "end";
  var fwd = best.querySelector(".pageForward");
  if (!fwd || /disabled/.test(fwd.className)) return "end";
  fwd.click();
  return "next";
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
    // Dấu đứng sau cùng là dấu thập phân: "408.461,54" (VN) hoặc "26,472,273.85" (bảng lương chốt).
    s = s.lastIndexOf('.') > s.lastIndexOf(',') ? s.replaceAll(',', '') : s.replaceAll('.', '').replaceAll(',', '.');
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
/// [mdy] = bảng lương chốt ghi Tháng/Ngày/Năm (09/01/2026 là 1/9).
String? parseCompanyDate(String raw, DateTime month, {bool mdy = false}) {
  final iso = RegExp(r'^\s*(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(raw);
  if (iso != null) {
    final mo = int.parse(iso.group(2)!), d = int.parse(iso.group(3)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return '${iso.group(1)}-${mo.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
  }
  final m = RegExp(r'(\d{1,2})[/\-](\d{1,2})(?:[/\-](\d{2,4}))?').firstMatch(raw.trim());
  if (m == null) return null;
  final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
  final d = mdy ? b : a;
  final mo = mdy ? a : b;
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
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

CompanyTrip? companyTripFromExtract(Map m, DateTime month, {bool mdy = false}) {
  final code = '${m['code'] ?? ''}'.trim().toUpperCase();
  if (!RegExp(r'^LT[0-9][0-9A-Z]{10,}').hasMatch(code)) return null;
  final dateRaw = '${m['date'] ?? ''}';
  final date = parseCompanyDate(dateRaw, month, mdy: mdy) ?? (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dateRaw) ? dateRaw : '${month.year}-${month.month.toString().padLeft(2, '0')}-01');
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
  // Bảng lương chốt: phí chuyến nằm ở "Phí học việc"/"Tổng phí học việc" (nếu "Tổng phí chuyến đi" = 0), tổng là "Tổng thu nhập".
  final chuyenDi = _lookupLabel(m, ['Tổng phí chuyến đi']);
  final hocViecTong = _lookupLabel(m, ['Tổng phí học việc']);
  final hocViec = _lookupLabel(m, ['Phí học việc']);
  final isChot = _lookupLabel(m, ['Tổng thu nhập']) != null;
  final chotPhi = !isChot ? null : ((chuyenDi != null && chuyenDi > 0) ? chuyenDi : (hocViecTong ?? hocViec));
  final phiDv = _lookupLabel(m, ['Phí dịch vụ'], excludeTongPrefix: true) ?? chotPhi;
  final tongPhi = _lookupLabel(m, ['Tổng phí dịch vụ', 'Tổng cộng']) ?? chotPhi;
  final tong = _lookupLabel(m, ['Tổng cộng', 'Tổng thu nhập']) ?? tongPhi;
  return CompanyTotals(
    ngayCong: _lookupLabel(m, ['Ngày công']),
    phiHocViec: _lookupLabel(m, ['Phí học việc']),
    luongCoBan: _lookupLabel(m, ['Lương cơ bản']),
    tangCa: _lookupLabel(m, ['Tăng ca']),
    phatTre: _lookupLabel(m, ['Phạt trễ']),
    phiDichVu: phiDv,
    phiCamTai: _lookupLabel(m, ['Phí cấm tải (nằm tải)', 'Phí cấm tải', 'Phí nằm tải']),
    phiCho: _lookupLabel(m, ['Phí chờ (tuyến IR)', 'Phí chờ']),
    phiBocXep: _lookupLabel(m, ['Phí bốc xếp', 'Tổng phí bốc xếp']),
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
  // Bảng lương chốt: nhãn "Lương tổng/chuyến/tăng ca" và số có thể nằm ở dòng kế tiếp.
  final gap = (label.startsWith('Lương ') && label != 'Lương cơ bản') ? r'\s{0,6}' : r'[ \t]*';
  final re = RegExp(
    escaped + gap + r'[:\-]?[ \t]*([0-9]{1,3}(?:\.[0-9]{3})+(?:,[0-9]+)?|[0-9]+(?:[.,][0-9]+)?|[0-9]+)',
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
  final phiDv = first(['Phí dịch vụ', 'Lương chuyến']);
  final tongPhi = first(['Tổng phí dịch vụ'], allowTong: true);
  final tong = first(['Tổng cộng', 'Lương tổng'], allowTong: true);
  var t = CompanyTotals(
    ngayCong: first(['Ngày công']),
    phiHocViec: first(['Phí học việc']),
    luongCoBan: first(['Lương cơ bản']),
    tangCa: first(['Tăng ca', 'Lương tăng ca']),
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
    dateOrder: next.dateOrder.isNotEmpty ? next.dateOrder : acc.dateOrder,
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
      final mdy = m['dateOrder'] == 'mdy' || RegExp(r'Tháng\s*/\s*Ngày\s*/\s*Năm', caseSensitive: false).hasMatch('${m['body'] ?? ''}') ||
          (m['trips'] is List && guessMdy([for (final e in m['trips'] as List) if (e is Map) '${e['date'] ?? ''}']));
      if (m['trips'] is List) {
        for (final e in (m['trips'] as List)) {
          if (e is Map) {
            final t = companyTripFromExtract(Map<String, dynamic>.from(e), month, mdy: mdy);
            if (t != null) trips.add(t);
          }
        }
      }
      if (trips.isEmpty) trips.addAll(parseCompanyTripsFromText('${m['body'] ?? s}', month));
      final footer = m['footer'] is Map ? '${(m['footer'] as Map)['text'] ?? ''}' : m['footer']?.toString();
      return CompanyReport(trips: trips, totals: totals, footer: footer, rawText: '${m['body'] ?? ''}', dateOrder: mdy ? 'mdy' : '');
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

/// Đoán thứ tự ngày từ dữ liệu: có ô thứ hai > 12 (và ô đầu ≤ 12) mà không ô đầu nào > 12 → Tháng/Ngày.
bool guessMdy(List<String> dates) {
  var firstOver = false, secondOver = false;
  for (final d in dates) {
    final m = RegExp(r'^\s*(\d{1,2})[/\-](\d{1,2})[/\-]\d{2,4}').firstMatch(d);
    if (m == null) continue;
    if (int.parse(m.group(1)!) > 12) firstOver = true;
    if (int.parse(m.group(2)!) > 12) secondOver = true;
  }
  return secondOver && !firstOver;
}

/// Tháng (yyyy-MM) có nhiều chuyến nhất trong bảng công ty: bảng lương chốt không theo tháng đang chọn.
String? reportDataMonth(List<CompanyTrip> trips) {
  final c = <String, int>{};
  for (final t in trips) {
    if (t.date.length >= 7) c[t.date.substring(0, 7)] = (c[t.date.substring(0, 7)] ?? 0) + 1;
  }
  if (c.isEmpty) return null;
  return (c.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
}

/// Kết quả kCheckTienScrollJs: đã cuộn tới đáy bảng chưa.
bool scrollAtBottom(String raw) {
  try {
    final m = jsonDecode(raw);
    if (m is! Map) return false;
    final top = (m['top'] as num).toDouble(), h = (m['h'] as num).toDouble(), ch = (m['ch'] as num).toDouble();
    return top + ch >= h - 4;
  } catch (_) {
    return false;
  }
}
