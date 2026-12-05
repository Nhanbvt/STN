
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'check_tien_extract.dart';
import 'check_tien_lock.dart';
import 'check_tien_match.dart';
import 'check_tien_models.dart';
import 'check_tien_prefs.dart';
import 'check_tien_url.dart';
import 'db.dart';

const _kRed = Color(0xFFB8470A);
const _kOrange = Color(0xFFFF7043);
const _kBg = Color(0xFFF2ECDF);
const _kGreen = Color(0xFF2E7D32);
const _kBlue = Color(0xFF1565C0);
const _kAmber = Color(0xFFE65100);
final _money = NumberFormat('#,###', 'vi_VN');
final _moneyDec = NumberFormat('#,##0.##', 'vi_VN');
String _vnd(num? v) => v == null ? '—' : '${_money.format(v.round())} đ';
String _vndD(num? v) => v == null ? '—' : '${_moneyDec.format(v)} đ';
String _ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
String _dmy(DateTime d) => DateFormat('dd/MM/yyyy').format(d);

typedef CheckTienFetcher = Future<CompanyReport> Function(String url, DateTime month, String email);
typedef AddTripFn = Future<bool> Function(CompanyTrip trip);

class CheckTienPage extends StatefulWidget {
  final CheckTienLock? lock;
  final String vehicle;
  final DateTime Function()? now;
  final CheckTienFetcher? fetcher;
  final AddTripFn? onAddTrip;
  const CheckTienPage({super.key, this.lock, this.vehicle = 'Xe Van < 1 Tấn', this.now, this.fetcher, this.onAddTrip});
  @override
  State<CheckTienPage> createState() => _CheckTienPageState();
}

class _CheckTienPageState extends State<CheckTienPage> {
  CheckTienLock? _lock;
  bool _ready = false, _unlocked = false, _busy = false, _showWeb = false, _settings = false;
  String _device = '', _err = '', _status = '';
  DateTime? _until;
  final _keyCtl = TextEditingController();
  final _mailCtl = TextEditingController();
  final _linkCtl = TextEditingController();
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime get _now => widget.now?.call() ?? DateTime.now();
  DateTime get _currentMonth => DateTime(_now.year, _now.month);
  bool get _isCurrentMonth => _ym(_month) == _ym(_currentMonth);
  /// Bảng lương chốt: không lọc theo tháng, app tự nhận tháng từ dữ liệu.
  bool get _isChot => reportKindOf(_linkCtl.text) == CheckTienReportKind.chot;
  CompanyReport? _report;
  CheckTienMatch? _match;
  Payroll? _payroll;
  List<CheckTienSnapshot> _history = [];
  List<String> _savedMonths = [];
  WebViewController? _web;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _keyCtl.dispose();
    _mailCtl.dispose();
    _linkCtl.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    _lock = widget.lock ?? await defaultCheckTienLock();
    await _refreshLock();
    if (_unlocked) await _loadUnlocked();
    if (mounted) setState(() => _ready = true);
  }

  Future<void> _refreshLock() async {
    final lock = _lock!;
    _device = await lock.deviceCode();
    _unlocked = await lock.isUnlocked();
    _until = await lock.activatedUntil();
    if (_unlocked && _until != null && !_now.isBefore(_until!)) {
      _unlocked = await lock.isUnlocked();
      _device = await lock.deviceCode();
      _until = await lock.activatedUntil();
    }
  }

  Future<void> _loadUnlocked() async {
    _mailCtl.text = (await DB.get('check_tien_email')).trim().toLowerCase();
    final link = await DB.get('check_tien_report_url');
    _linkCtl.text = link.isEmpty ? kCheckTienDefaultReportBase : link;
    _savedMonths = await DB.checkTienMonthsWithSnapshot(email: _mailCtl.text.isEmpty ? null : _mailCtl.text);
    await _loadSnapshotForMonth();
  }

  Future<void> _loadSnapshotForMonth() async {
    final email = _mailCtl.text.trim().toLowerCase();
    final snap = await DB.latestCheckTienSnapshot(month: _ym(_month), email: email.isEmpty ? null : email);
    _history = await DB.checkTienHistory(month: _ym(_month), email: email.isEmpty ? null : email);
    if (snap == null) {
      _report = null;
      _match = null;
      _payroll = null;
      return;
    }
    _report = CompanyReport(trips: snap.trips, totals: snap.totals, rawText: '');
    await _recompute(snap.trips, snap.totals, persist: false, checkedAt: snap.checkedAt);
  }

  Future<void> _recompute(List<CompanyTrip> trips, CompanyTotals totals, {required bool persist, String? checkedAt}) async {
    final so = (await DB.trips()).where((t) => normDate(t.date).startsWith(_ym(_month))).toList();
    _match = matchCompanyWithSo(trips, so);
    _payroll = Payroll.of(so, month: _month);
    if (persist) {
      final email = _mailCtl.text.trim().toLowerCase();
      await DB.saveCheckTienSnapshot(CheckTienSnapshot(
        month: _ym(_month),
        email: email,
        checkedAt: checkedAt ?? _now.toIso8601String(),
        trips: trips,
        totals: totals,
        matchPct: _match!.pct.toDouble(),
        khop: _match!.khop.length,
        lech: _match!.lech.length,
        thieu: _match!.thieu.length,
        chuaCo: _match!.chuaCo.length,
        soTripMoney: _match!.soTripMoney,
        soTong: _payroll!.tong,
        ctyPhiDv: totals.phiDichVu,
        ctyTong: totals.tongCong,
      ));
      _savedMonths = await DB.checkTienMonthsWithSnapshot(email: email.isEmpty ? null : email);
      _history = await DB.checkTienHistory(month: _ym(_month), email: email.isEmpty ? null : email);
    }
  }

  Future<void> _activate() async {
    setState(() => _err = '');
    final msg = await _lock!.tryActivate(_keyCtl.text);
    if (!mounted) return;
    if (msg != null) {
      setState(() => _err = msg);
      return;
    }
    await _refreshLock();
    await _loadUnlocked();
    if (mounted) setState(() {});
  }

  Future<void> _copyDevice() async {
    await Clipboard.setData(ClipboardData(text: _device));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã sao chép mã máy')));
  }

  Future<void> _check() async {
    final email = _mailCtl.text.trim().toLowerCase();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _status = 'Nhập email tài xế (viết thường).');
      return;
    }
    await DB.set('check_tien_email', email);
    setState(() { _busy = true; _status = 'Đang đọc bảng công ty…'; _showWeb = false; });
    final url = checkTienReportUrl(month: _month, email: email, reportBase: _linkCtl.text);
    try {
      late CompanyReport report;
      if (widget.fetcher != null) {
        report = await widget.fetcher!(url, _month, email);
      } else {
        report = await _fetchViaWeb(url, email);
      }
      if (report.trips.isEmpty) {
        await _fallbackToSaved('Trang công ty không có chuyến nào cho email này ở tháng ${_month.month}/${_month.year}.');
        return;
      }
      var note = '';
      if (_isChot || report.dateOrder == 'mdy') {
        final dm = reportDataMonth(report.trips);
        if (dm != null) {
          final p = dm.split('-');
          final m = DateTime(int.parse(p[0]), int.parse(p[1]));
          note = 'Bảng này là lương chốt tháng ${m.month}/${m.year}';
          if (_ym(m) != _ym(_month)) {
            note += ' (anh đang chọn tháng ${_month.month}/${_month.year}) · đã chuyển sang so tháng ${m.month}/${m.year}.';
            _month = m;
            _history = [];
          } else {
            note += '.';
          }
        }
      }
      if (!(_isChot || report.dateOrder == 'mdy')) {
        // Bảng tháng đang chạy giữ ~30 ngày: tháng nào cũng kiểm tra trực tiếp được, chỉ giữ dòng của tháng đang chọn.
        final ym = _ym(_month);
        final inMonth = report.trips.where((t) => t.date.startsWith(ym)).toList();
        if (inMonth.isEmpty) {
          await _fallbackToSaved('Trang công ty không còn chuyến tháng ${_month.month}/${_month.year}.');
          return;
        }
        if (inMonth.length != report.trips.length) {
          report = CompanyReport(trips: inMonth, totals: report.totals, footer: report.footer, rawText: report.rawText, dateOrder: report.dateOrder);
          note = 'Chỉ so ${inMonth.length} chuyến của tháng ${_month.month}/${_month.year} trên trang công ty.';
        }
      }
      _report = report;
      await _recompute(report.trips, report.totals, persist: true);
      if (mounted) setState(() { _busy = false; _status = note; });
    } catch (e) {
      if (mounted) setState(() { _busy = false; _status = 'Không đọc được bảng công ty. Anh có thể mở trang để xem trực tiếp.'; });
    }
  }

  /// Trang công ty không còn dữ liệu tháng đang chọn → hiện bản đã lưu trên máy (nếu có) và nói rõ.
  Future<void> _fallbackToSaved(String why) async {
    await _loadSnapshotForMonth();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = _report != null ? '$why Đang hiện bản đã lưu trên máy.' : '$why Máy cũng chưa có bản lưu của tháng này.';
    });
  }

  Future<CompanyReport> _fetchViaWeb(String url, String email) async {
    final ctl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..loadRequest(Uri.parse(url));
    setState(() { _web = ctl; });
    final deadline = DateTime.now().add(const Duration(seconds: 75));
    var lastAcc = 0;
    var stagnant = 0;
    var prepared = false;
    CompanyReport acc = const CompanyReport(trips: [], totals: CompanyTotals());
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!mounted) throw Exception('closed');
      try {
        if (!prepared || acc.trips.isEmpty) {
          await ctl.runJavaScript(checkTienPrepareScript(email));
          prepared = true;
        }
        await ctl.runJavaScript(kCheckTienNetPatchJs);
        final raw = await ctl.runJavaScriptReturningResult(kCheckTienExtractJs);
        final parsed = parseExtractResult(_unwrapJs(raw), _month);
        if (parsed == null) continue;
        acc = mergeCompanyReports(acc, parsed);
        final total = footerTotal(acc.footer, acc.rawText ?? '');
        final n = acc.trips.length;
        if (n <= lastAcc) {
          stagnant++;
        } else {
          stagnant = 0;
          lastAcc = n;
        }
        if (total != null && n >= total && n > 0) break;
        var atBottom = false;
        if (n > 0 || (parsed.rawText ?? '').contains('Mã trip') || (parsed.rawText ?? '').contains('Mã chuyến') || (parsed.rawText ?? '').contains('Ngày công')) {
          atBottom = scrollAtBottom(_unwrapJs(await ctl.runJavaScriptReturningResult(kCheckTienScrollJs)));
        }
        // Bảng chia trang (bảng lương chốt 100 dòng/trang): cuộn hết trang này mà chưa đủ tổng thì sang trang sau.
        if (atBottom && stagnant >= 3 && total != null && n < total) {
          final r = _unwrapJs(await ctl.runJavaScriptReturningResult(kCheckTienNextPageJs));
          if (r.contains('next')) {
            stagnant = 0;
            await Future<void>.delayed(const Duration(milliseconds: 1200));
          }
        }
        // chỉ dừng sớm khi không có footer tổng, đã cuộn mãi mà không thêm được mã
        if (stagnant >= 12 && n > 0 && (total == null || n >= total)) break;
      } catch (_) {}
    }
    if (acc.trips.isEmpty && (acc.rawText == null || acc.rawText!.isEmpty)) {
      throw Exception('timeout');
    }
    return acc;
  }

  String _unwrapJs(dynamic raw) {
    var s = '$raw';
    if (s.startsWith('"') && s.endsWith('"')) {
      try { s = jsonDecode(s) as String; } catch (_) { s = s.substring(1, s.length - 1); }
    }
    return s;
  }

  Future<void> _saveLink() async {
    final n = normalizeReportBase(_linkCtl.text);
    _linkCtl.text = n;
    await DB.set('check_tien_report_url', n);
    if (mounted) setState(() {});
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã lưu link báo cáo')));
  }

  Future<void> _resetLink() async {
    _linkCtl.text = kCheckTienDefaultReportBase;
    await DB.set('check_tien_report_url', kCheckTienDefaultReportBase);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(backgroundColor: _kBg, body: Center(child: CircularProgressIndicator(color: _kRed)));
    }
    if (!_unlocked) return _lockScreen();
    return _mainScreen();
  }

  Widget _lockScreen() {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(title: const Text('Check tiền công ty')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        children: [
          const Text('Mã máy', style: TextStyle(fontSize: 12, color: Colors.black54, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(color: kPaperCard, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFD9CFBB))),
            child: Row(children: [
              Expanded(child: SelectableText(_device, style: const TextStyle(fontFamily: kFontMono, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 1))),
              IconButton(tooltip: 'Sao chép', onPressed: _copyDevice, icon: const Icon(Icons.copy, color: _kRed)),
            ]),
          ),
          const SizedBox(height: 8),
          Text('Gửi mã này để nhận mã kích hoạt. Mỗi máy một mã, cài lại app sẽ ra mã mới.', style: TextStyle(fontSize: 12.5, height: 1.35, color: Colors.grey.shade700)),
          const SizedBox(height: 20),
          const Text('Mã kích hoạt', style: TextStyle(fontSize: 12, color: Colors.black54, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _keyCtl,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.visiblePassword,
            decoration: InputDecoration(
              hintText: 'Dán mã kích hoạt',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
            ),
            onSubmitted: (_) => _activate(),
          ),
          if (_err.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(_err, style: const TextStyle(color: _kRed, fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _kRed, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
              onPressed: _activate,
              child: const Text('Kích hoạt', style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white, fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mainScreen() {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        title: const Text('Check tiền công ty'),
        actions: [
          IconButton(tooltip: 'Cài đặt link', onPressed: () => setState(() => _settings = !_settings), icon: const Icon(Icons.settings_outlined)),
        ],
      ),
      bottomNavigationBar: SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: FilledButton(
          onPressed: _busy ? null : _check,
          child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: kCream)) : const Text('Kiểm tra', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        ),
      )),
      body: Stack(children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            if (_until != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('Đã mở đến ${_dmy(_until!)}', style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700, fontWeight: FontWeight.w600)),
              ),
            if (_settings) _linkSettings(),
            const Text('Email tài xế', style: TextStyle(fontSize: 12, color: Colors.black54, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            TextField(
              controller: _mailCtl,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(hintText: 'email@ví dụ.com', prefixIcon: const Icon(Icons.email_outlined)),
            ),
            const SizedBox(height: 4),
            Text('Viết thường, không viết hoa. App nhớ email này.', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
            const SizedBox(height: 12),
            _monthBar(),
            const SizedBox(height: 8),
            Text(_isChot ? 'Bảng lương chốt: app tự nhận tháng theo dữ liệu trong bảng và so trip theo mã. Tháng đã kiểm tra được lưu trên máy.' : 'Tháng nào cũng bấm Kiểm tra được khi trang công ty còn dữ liệu (khoảng 30 ngày gần nhất). Hết dữ liệu thì app hiện bản đã lưu trên máy.', style: TextStyle(fontSize: 11.5, height: 1.35, color: Colors.grey.shade700)),
            const SizedBox(height: 12),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_status, style: const TextStyle(color: _kAmber, height: 1.3)),
              if (!_busy && _status.contains('xem trực tiếp'))
                TextButton(onPressed: () => setState(() => _showWeb = true), child: const Text('Xem trang công ty')),
            ],
            if (_match != null && _report != null) ...[
              const SizedBox(height: 12),
              _resultHeader(),
              const SizedBox(height: 10),
              _groups(),
              const SizedBox(height: 12),
              _historyCard(),
              const SizedBox(height: 12),
              _totalsCard(),
            ],
          ],
        ),
        if ((_busy && !_showWeb && widget.fetcher == null) || _showWeb)
          Positioned.fill(
            child: _showWeb
                ? Material(
                    color: _kBg,
                    child: Column(children: [
                      Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => setState(() => _showWeb = false), child: const Text('Đóng trang'))),
                      Expanded(child: _web == null ? const Center(child: Text('Chưa mở được trang')) : WebViewWidget(controller: _web!)),
                    ]),
                  )
                : IgnorePointer(
                    child: Opacity(
                      opacity: 0.01,
                      child: _web == null ? const SizedBox.shrink() : WebViewWidget(controller: _web!),
                    ),
                  ),
          ),
      ]),
    );
  }

  Widget _linkSettings() {
    return Card(elevation: 0, color: kPaperCard, shape: kCardShape, 
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Link báo cáo công ty', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          TextField(controller: _linkCtl, maxLines: 2, decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), hintText: 'Dán link mới')),
          Row(children: [
            TextButton(onPressed: _resetLink, child: const Text('Dùng link mặc định')),
            const Spacer(),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: _kRed), onPressed: _saveLink, child: const Text('Lưu')),
          ]),
        ]),
      ),
    );
  }

  Widget _monthBar() {
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kInk))),
      child: Row(children: [
        IconButton(onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_left, color: kInkFaint)),
        Expanded(
          child: InkWell(
            onTap: _pickMonth,
            child: Column(children: [
              Text('Tháng ${_month.month} / ${_month.year}', textAlign: TextAlign.center, style: const TextStyle(fontFamily: kFontSerif, fontWeight: FontWeight.w500, fontSize: 20, color: kInk)),
              Text(
                _isChot ? 'Bảng lương chốt · tự nhận tháng' : _isCurrentMonth ? 'Tháng hiện tại · kiểm tra trực tiếp' : (_savedMonths.contains(_ym(_month)) ? 'Có bản lưu · kiểm tra lại được' : 'Kiểm tra trực tiếp'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: kInkFaint),
              ),
            ]),
          ),
        ),
        IconButton(onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right, color: kInkFaint)),
      ]),
    );
  }

  Future<void> _shiftMonth(int d) async {
    setState(() => _month = DateTime(_month.year, _month.month + d));
    await _loadSnapshotForMonth();
    if (mounted) setState(() {});
  }

  Future<void> _pickMonth() async {
    final months = <String>{_ym(_currentMonth), _ym(DateTime(_currentMonth.year, _currentMonth.month - 1)), ..._savedMonths};
    final items = months.toList()..sort();
    final sel = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(12), child: Text('Chọn tháng lương', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          for (final ym in items.reversed)
            ListTile(
              title: Text('Tháng ${ym.substring(5)}/${ym.substring(0, 4)}'),
              subtitle: Text(ym == _ym(_currentMonth) ? 'Tháng hiện tại' : (_savedMonths.contains(ym) ? 'Có bản lưu · kiểm tra lại được' : 'Kiểm tra trực tiếp')),
              selected: ym == _ym(_month),
              onTap: () => Navigator.pop(c, ym),
            ),
        ]),
      ),
    );
    if (sel == null) return;
    final p = sel.split('-');
    setState(() => _month = DateTime(int.parse(p[0]), int.parse(p[1])));
    await _loadSnapshotForMonth();
    if (mounted) setState(() {});
  }

  Widget _resultHeader() {
    final m = _match!;
    final nLech = m.lech.length + m.saiNgay.length;
    Widget stat(String k, int v, Color c) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(k, style: const TextStyle(fontSize: 11, color: kInkFaint)),
      Text('$v', style: TextStyle(fontFamily: kFontSerif, fontSize: 22, fontWeight: FontWeight.w500, color: c)),
    ]));
    final segs = <(int, Color)>[(m.khop.length, _kGreen), (nLech, _kRed), (m.thieu.length, _kAmber)].where((e) => e.$1 > 0).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(color: kPaperCard, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFD9CFBB)), boxShadow: const [BoxShadow(color: Color(0xFFD9CFBB), offset: Offset(0, 2))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Tháng ${_month.month} / ${_month.year} · khớp'.toUpperCase(), style: const TextStyle(fontSize: 11, color: kInkFaint, letterSpacing: 0.7)),
          Text('${m.khop.length}/${m.companyCount} trip', style: const TextStyle(fontFamily: kFontMono, fontSize: 11, color: kInkFaint)),
        ]),
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text('${m.pct}', style: const TextStyle(fontFamily: kFontSerif, fontSize: 52, height: 1.1, letterSpacing: -1, color: kInk)),
          const Text('%', style: TextStyle(fontFamily: kFontSerif, fontSize: 26, color: kInkFaint)),
        ]),
        const SizedBox(height: 4),
        if (segs.isNotEmpty) SizedBox(height: 8, child: Row(children: [
          for (var i = 0; i < segs.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            Expanded(flex: segs[i].$1, child: Container(decoration: BoxDecoration(color: segs[i].$2, borderRadius: BorderRadius.circular(2)))),
          ],
        ])),
        const SizedBox(height: 12),
        Row(children: [
          stat('Khớp', m.khop.length, _kGreen),
          stat('Lệch', nLech, _kRed),
          stat('Thiếu', m.thieu.length, _kAmber),
          stat('Chưa có', m.chuaCo.length, kInk),
        ]),
        const SizedBox(height: 10),
        Text('Tổng sổ ${_vnd(_payroll?.tong)}  ·  Công ty ${_vndD(_report!.totals.tongCong)}', style: const TextStyle(fontSize: 12, color: kInkSoft)),
        if (_payroll != null && _report!.totals.tongCong != null)
          Text('Lệch ${_vnd((_payroll!.tong) - _report!.totals.tongCong!)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _kRed)),
      ]),
    );
  }

  Widget _groups() {
    final m = _match!;
    return Column(children: [
      _group('Khớp tiền', m.khop.length, _kGreen, const Color(0xFFE8F5E9), Icons.check_circle, [
        for (final p in m.khop) _tripLine(p, kind: 'khop'),
      ]),
      if (m.saiNgay.isNotEmpty)
        _group('Đúng tiền, lệch ngày', m.saiNgay.length, _kAmber, const Color(0xFFFFF8E1), Icons.event_busy, [
          for (final p in m.saiNgay) _tripLine(p, kind: 'ngay'),
        ]),
      _group('Lệch tiền', m.lech.length, _kAmber, const Color(0xFFFFF3E0), Icons.error_outline, [
        for (final p in m.lech) _tripLine(p, kind: 'lech'),
      ]),
      _group('Công ty có, sổ thiếu', m.thieu.length, _kRed, const Color(0xFFFFEBEE), Icons.add_circle_outline, [
        for (final p in m.thieu) _tripLine(p, kind: 'thieu'),
      ]),
      _group('Sổ có, công ty chưa có', m.chuaCo.length, _kBlue, const Color(0xFFE3F2FD), Icons.hourglass_empty, [
        for (final p in m.chuaCo) _tripLine(p, kind: 'chua'),
      ]),
      if (m.khongMa.isNotEmpty)
        _group('Chuyến trong sổ chưa có mã', m.khongMa.length, Colors.blueGrey, const Color(0xFFECEFF1), Icons.help_outline, [
          for (final t in m.khongMa) _noCodeLine(t),
        ]),
    ]);
  }

  Widget _group(String title, int n, Color color, Color bg, IconData icon, List<Widget> kids) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: kPaperCard, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFD9CFBB))),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: title != 'Khớp tiền' && n > 0 && n <= 8,
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          backgroundColor: kPaperCard,
          collapsedBackgroundColor: kPaperCard,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          title: Text(title, style: TextStyle(fontFamily: kFontSerif, fontSize: 16, fontWeight: FontWeight.w500, color: color)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(border: Border.all(color: color), borderRadius: BorderRadius.circular(3)),
              child: Text('$n', style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12)),
            ),
            const Icon(Icons.expand_more, color: kInkFaint),
          ]),
          children: kids.isEmpty ? [const SizedBox(height: 4)] : kids,
        ),
      ),
    );
  }

  String _dm(String ymd) {
    final d = normDate(ymd).split('-');
    return d.length == 3 ? '${d[2]}/${d[1]}' : ymd;
  }

  Widget _noCodeLine(Trip t) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: kRuleSoft))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${_dm(t.date)}  ·  ${t.fromText} > ${t.toText}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          Text('Sổ ${_vnd(t.price)}  ·  chưa ghi mã trip nên không so được', style: const TextStyle(fontSize: 12.5)),
        ]),
      ),
    );
  }

  Widget _tripLine(CheckTienPair p, {required String kind}) {
    final date = (p.company?.date ?? p.so?.date ?? '').split('-');
    final dmy = date.length == 3 ? '${date[2]}/${date[1]}' : '';
    final code = p.code;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: kRuleSoft))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (dmy.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: _kRed, borderRadius: BorderRadius.circular(3)),
                child: Text(dmy, style: const TextStyle(color: kCream, fontFamily: kFontMono, fontSize: 12)),
              ),
            const SizedBox(width: 6),
            Expanded(child: Text(code, style: const TextStyle(fontFamily: kFontMono, fontSize: 12, color: kInkSoft))),
          ]),
          if (kind == 'lech') ...[
            const SizedBox(height: 4),
            Text('Sổ ${_vnd(p.so?.price)}  ·  Công ty ${_vnd(p.company?.feeRound)}', style: const TextStyle(fontSize: 12.5)),
            Text('Lệch ${_vnd((p.so?.price ?? 0) - (p.company?.feeRound ?? 0))}', style: const TextStyle(fontWeight: FontWeight.w700, color: _kAmber)),
          ],
          if (kind == 'ngay') ...[
            const SizedBox(height: 4),
            Text('Ngày sổ ${_dm(p.so!.date)}  ·  Ngày công ty ${_dm(p.company!.date)}  ·  ${_vnd(p.so?.price)}', style: const TextStyle(fontSize: 12.5)),
            const Text('Tiền đúng. Kiểm tra ngày hoàn thành bằng Đối chiếu SPX.', style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: _kAmber)),
          ],
          if (kind == 'thieu') ...[
            const SizedBox(height: 4),
            Text('${p.company?.km == null ? '' : '${_moneyDec.format(p.company!.km)} km  ·  '}Công ty ${_vnd(p.company?.feeRound)}', style: const TextStyle(fontSize: 12.5)),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _kRed, visualDensity: VisualDensity.compact),
                onPressed: widget.onAddTrip == null || p.company == null
                    ? null
                    : () async {
                        final ok = await widget.onAddTrip!(p.company!);
                        if (ok && mounted) {
                          await _recompute(_report!.trips, _report!.totals, persist: true);
                          if (mounted) setState(() {});
                        }
                      },
                child: const Text('Thêm vào sổ'),
              ),
            ),
          ],
          if (kind == 'chua') ...[
            const SizedBox(height: 4),
            Text('Sổ ${_vnd(p.so?.price)}  ·  Công ty chưa có', style: const TextStyle(fontSize: 12.5)),
            const Text('Công ty có thể cập nhật trễ vài ngày.', style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: _kBlue)),
          ],
        ]),
      ),
    );
  }

  Widget _historyCard() {
    if (_history.isEmpty) return const SizedBox.shrink();
    return Card(elevation: 0, color: kPaperCard, shape: kCardShape, 
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Lịch sử kiểm tra', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 8),
          for (final h in _history)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Expanded(child: Text(_fmtWhen(h.checkedAt), style: const TextStyle(fontSize: 12.5))),
                Text('${(h.matchPct ?? 0).round()}%', style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
        ]),
      ),
    );
  }

  String _fmtWhen(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    return DateFormat('dd/MM HH:mm').format(d);
  }

  Widget _totalsCard() {
    final c = _report!.totals;
    final p = _payroll;
    Widget row(String label, String so, String cty, {bool mark = false, bool bad = false, bool approx = false}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(flex: 6, child: Text(label, style: const TextStyle(fontSize: 12.5))),
          Expanded(flex: 4, child: Text(so, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12))),
          Expanded(flex: 4, child: Text(cty, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12))),
          SizedBox(
            width: 20,
            child: mark
                ? Icon(bad ? Icons.cancel : (approx ? Icons.change_circle : Icons.check_circle), size: 15, color: bad ? _kRed : (approx ? _kAmber : _kGreen))
                : const SizedBox.shrink(),
          ),
        ]),
      );
    }

    bool close(num? a, num? b) => a != null && b != null && (a - b).abs() < 1;
    return Card(elevation: 0, color: kPaperCard, shape: kCardShape, 
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Bảng tổng', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 6),
          Row(children: [
            const Expanded(flex: 6, child: Text('Khoản mục', style: TextStyle(fontSize: 11, color: Colors.black54, fontWeight: FontWeight.w700))),
            const Expanded(flex: 4, child: Text('Sổ', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: Colors.black54, fontWeight: FontWeight.w700))),
            const Expanded(flex: 4, child: Text('Công ty', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: Colors.black54, fontWeight: FontWeight.w700))),
            const SizedBox(width: 20),
          ]),
          const Divider(),
          row('Ngày công', p == null ? '—' : '${p.cong}', c.ngayCong == null ? '—' : '${c.ngayCong}', mark: p != null && c.ngayCong != null, bad: p != null && c.ngayCong != null && (p.cong - c.ngayCong!).abs() > 0.05),
          row('Phí học việc', '—', _vnd(c.phiHocViec)),
          row('Lương cơ bản', _vnd(p?.luong), _vnd(c.luongCoBan), mark: p != null && c.luongCoBan != null, bad: !close(p?.luong, c.luongCoBan)),
          row('Tăng ca', _vnd(p?.tangCa), _vndD(c.tangCa), mark: p != null && c.tangCa != null, approx: p != null && c.tangCa != null && !close(p.tangCa, c.tangCa), bad: false),
          row('Phạt trễ', '—', _vnd(c.phatTre)),
          row('Phí dịch vụ', _vnd(_match?.soTripMoney), _vnd(c.phiDichVu), mark: true, bad: !close(_match?.soTripMoney, c.phiDichVu)),
          row('Phí cấm tải (nằm tải)', '—', _vnd(c.phiCamTai)),
          row('Phí chờ (tuyến IR)', '—', _vnd(c.phiCho)),
          row('Phí bốc xếp', '—', _vnd(c.phiBocXep)),
          row('Phí kiểm đếm', '—', _vnd(c.phiKiemDem)),
          const Divider(),
          row('Tổng phí dịch vụ', _vnd(_match?.soTripMoney), _vnd(c.tongPhiDichVu ?? c.phiDichVu), mark: true, bad: !close(_match?.soTripMoney, c.tongPhiDichVu ?? c.phiDichVu)),
          row('Tổng cộng', _vnd(p?.tong), _vnd(c.tongCong), mark: true, bad: !close(p?.tong, c.tongCong)),
        ]),
      ),
    );
  }
}
