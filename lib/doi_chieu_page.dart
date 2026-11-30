import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'db.dart';
import 'doi_chieu.dart';
import 'spx_capture.dart';
import 'spx_parser.dart';
import 'spx_pending.dart';

const _kRed = Color(0xFFD32F2F);
const _kBg = Color(0xFFF5F5F5);
const _kGreen = Color(0xFF2E7D32);
const _kBlue = Color(0xFF1565C0);
const _kAmber = Color(0xFFE65100);

String _ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
String _dm(String ymd) {
  final p = normYmd(ymd).split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}' : ymd;
}

/// Nguồn dữ liệu cho màn Đối chiếu (thay được trong test).
class DoiChieuSource {
  Future<List<SpxScan>> scans() => DB.spxScans();
  Future<List<Trip>> trips() => DB.trips();
  Future<List<DateFix>> fixes() => DB.dateFixes();
  Future<int> ingest() => ingestSpxCaptures();
  Future<DateFix?> fixDate(int tripId, String newDate, String code) => DB.fixTripDate(tripId, newDate, code: code);
  Future<bool> undo(int fixId) => DB.undoDateFix(fixId);
  Future<bool> addPending(SpxScan s) => DB.addPendingFromScan(s);
  Future<List<TripSyncLog>> syncs() => DB.tripSyncLogs();
  Future<String?> applySync(List<TripSync> c) => DB.applyTripSyncs(c);
  Future<bool> undoSync(int id) => DB.undoTripSync(id);
  Future<int> undoBatch(String batch) => DB.undoTripSyncBatch(batch);
  Future<void> deleteTrip(int id) async => DB.deleteTrip(id);
  Future<void> restoreTrip(Trip t) => DB.restoreTrip(t);
}

class DoiChieuPage extends StatefulWidget {
  final DoiChieuSource? source;
  final String? vehicle;
  final DateTime? initialMonth;
  final DateTime Function()? now;
  /// Bước 3: mở Check tiền công ty (màn đó vẫn cần mã kích hoạt).
  final VoidCallback? onOpenCheckTien;
  const DoiChieuPage({super.key, this.source, this.vehicle, this.initialMonth, this.now, this.onOpenCheckTien});
  @override
  State<DoiChieuPage> createState() => _DoiChieuPageState();
}

class _DoiChieuPageState extends State<DoiChieuPage> with WidgetsBindingObserver {
  late final DoiChieuSource _src = widget.source ?? DoiChieuSource();
  late DateTime _month;
  List<SpxScan> _scans = [];
  List<Trip> _trips = [];
  List<DateFix> _fixes = [];
  List<TripSyncLog> _syncs = [];
  DoiChieuResult? _r;
  bool _loading = true, _busy = false;
  /// Dòng thống kê anh đã dò xong (bấm X), chỉ ẩn trong lần mở màn này: bên|mã.
  final Set<String> _hidden = {};
  StreamSubscription? _sub;

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final n = widget.initialMonth ?? _now;
    _month = DateTime(n.year, n.month);
    WidgetsBinding.instance.addObserver(this);
    _sub = SpxCapture.instance.events.listen((e) {
      if (e == 'captures' && mounted) _reload(ingest: true);
    });
    _reload(ingest: widget.source == null);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Quay lại từ app Tài xế: đọc ngay các thẻ vừa cuộn.
    if (state == AppLifecycleState.resumed && mounted) _reload(ingest: true);
  }

  Future<void> _reload({bool ingest = false}) async {
    if (ingest) {
      try { await _src.ingest(); } catch (_) {}
    }
    _scans = await _src.scans();
    _trips = await _src.trips();
    _fixes = await _src.fixes();
    try { _syncs = await _src.syncs(); } catch (_) { _syncs = []; }
    _r = doiChieu(_ym(_month), _scans, _trips, fixes: _fixes);
    if (widget.source == null) {
      try { await SpxCapture.instance.syncDoiChieu(from: '${_ym(_month)}-01'); } catch (_) {}
    }
    if (mounted) setState(() => _loading = false);
  }

  void _snack(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _rescan() async {
    if (_busy) return;
    setState(() => _busy = true);
    final before = _r?.scanned.length ?? 0;
    await _reload(ingest: true);
    if (!mounted) return;
    setState(() => _busy = false);
    final after = _r?.scanned.length ?? 0;
    _snack(after > before ? 'Đã đọc thêm ${after - before} chuyến' : 'Không có thẻ mới. Mở tab Đã giao hàng trên app Tài xế và cuộn tiếp.');
  }

  void _shiftMonth(int d) {
    setState(() => _month = DateTime(_month.year, _month.month + d));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final empty = r == null || r.scanned.isEmpty;
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kRed,
        foregroundColor: Colors.white,
        title: const Text('Đối chiếu SPX', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (!empty) IconButton(tooltip: 'Cách quét', onPressed: _showGuide, icon: const Icon(Icons.help_outline)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () => _reload(ingest: true),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                children: empty ? _emptyBody() : _resultBody(r),
              ),
            ),
    );
  }

  Widget _monthBar({required bool showLabel}) {
    final r = _r;
    String caption = 'Chưa có lần quét tháng này';
    if (r != null && r.scanned.isNotEmpty) {
      final last = (r.scanned.map((e) => e.seenAt).where((e) => e.isNotEmpty).toList()..sort());
      final t = last.isEmpty ? null : DateTime.tryParse(last.last);
      caption = t == null ? 'có thể quét lại' : 'Quét lúc ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} ${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}  ·  có thể quét lại';
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (showLabel)
        const Padding(
          padding: EdgeInsets.only(bottom: 6),
          child: Text('Tháng đối chiếu', style: TextStyle(fontSize: 12, color: Colors.black54, fontWeight: FontWeight.w600)),
        ),
      Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300)),
        child: Row(children: [
          IconButton(key: const ValueKey('dc-prev'), onPressed: () => _shiftMonth(-1), icon: Icon(Icons.chevron_left, color: Colors.grey.shade700)),
          Expanded(
            child: Column(children: [
              Text('Tháng ${_month.month}/${_month.year}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: _kRed)),
              Text(caption, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.grey.shade600, height: 1.2)),
            ]),
          ),
          IconButton(key: const ValueKey('dc-next'), onPressed: () => _shiftMonth(1), icon: Icon(Icons.chevron_right, color: Colors.grey.shade700)),
        ]),
      ),
    ]);
  }

  List<Widget> _emptyBody() => [
        _monthBar(showLabel: true),
        ..._dupGroup(),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
            child: Column(children: [
              Icon(Icons.compare_arrows, size: 36, color: Colors.grey.shade500),
              const SizedBox(height: 8),
              Text('Chưa quét chuyến nào tháng ${_month.month}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 6),
              Text('Mở app Tài xế, cuộn tab Đã giao hàng. STN tự đọc từng thẻ và so với sổ.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700, height: 1.35)),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        _guideCard(),
        const SizedBox(height: 8),
        _dateRuleCard(),
        const SizedBox(height: 14),
        SizedBox(
          height: 46,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _kRed, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: _busy ? null : _rescan,
            icon: const Icon(Icons.refresh, color: Colors.white),
            label: const Text('Quét lại', style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white, fontSize: 15)),
          ),
        ),
        const SizedBox(height: 10),
        Text('Sau khi cuộn xong, quay lại đây. App tự đối chiếu với sổ theo từng tháng.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
      ];

  Widget _guideCard() {
    Widget step(int n, String t) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(radius: 11, backgroundColor: _kRed, child: Text('$n', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: const TextStyle(fontSize: 13.5, height: 1.35))),
          ]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Cách quét tab Đã giao hàng', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          step(1, 'Mở app Tài xế (SPX).'),
          step(2, 'Vào Line Haul, chọn tab Đã giao hàng.'),
          step(3, 'Cuộn hết danh sách chuyến trong tháng. STN tự đọc mã trip, ngày, nơi đi, nơi đến.'),
          step(4, 'Khi cần ngày chuẩn, bấm vào chuyến và mở Thông tin nhiệm vụ. App đọc dòng “Đã giao hàng”.'),
        ]),
      ),
    );
  }

  Widget _dateRuleCard() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xFFFFEBEE), borderRadius: BorderRadius.circular(12)),
        child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.event_available, color: _kRed, size: 20),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Ngày chuẩn là ngày “Đã giao hàng”, không phải ngày trên thẻ.\n\n'
              'Ví dụ: chuyến chạy 29/11 nhưng hoàn thành 14:40 ngày 30/11 thì tính vào 30/11. '
              'Nếu chưa mở chi tiết, app dùng ngày trên thẻ (qua đêm thì cộng một ngày) và gắn nhãn chưa xác nhận.',
              style: TextStyle(fontSize: 12.5, height: 1.35),
            ),
          ),
        ]),
      );

  void _showGuide() {
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [_guideCard(), const SizedBox(height: 8), _dateRuleCard()])),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('ĐÓNG'))],
      ),
    );
  }

  List<Widget> _resultBody(DoiChieuResult r) {
    final need = r.canXemMa;
    final pct = r.scanned.isEmpty ? 0.0 : r.khopMa / r.scanned.length;
    return [
      _monthBar(showLabel: false),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.black87)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(r.fromDate == null ? 'Đã quét ${r.scanned.length} chuyến tháng ${_month.month}' : 'Đã quét ${r.scanned.length} chuyến tháng ${_month.month}, từ ${_dm(r.fromDate!)} đến ${_dm(r.toDate!)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, height: 1.3)),
          const SizedBox(height: 10),
          ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: pct, minHeight: 10, color: _kGreen, backgroundColor: const Color(0xFFE0E0E0))),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text('${r.khopMa}/${r.scanned.length} mã trip khớp sổ', key: const ValueKey('dc-khop-ma'), style: const TextStyle(color: _kGreen, fontWeight: FontWeight.w700, fontSize: 13))),
            if (need > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFFFFF3E0), borderRadius: BorderRadius.circular(11)),
                child: Text('$need mã cần xem', style: const TextStyle(color: _kAmber, fontWeight: FontWeight.w700, fontSize: 12)),
              ),
          ]),
          if (r.saiNgay.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Bước sau: ${r.saiNgay.length} chuyến khớp mã nhưng lệch ngày', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          ],
        ]),
      ),
      const SizedBox(height: 10),
      _statsCard(r),
      const SizedBox(height: 12),
      SizedBox(
        height: 46,
        child: FilledButton.icon(
          key: const ValueKey('dc-rescan'),
          style: FilledButton.styleFrom(backgroundColor: _kRed, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          onPressed: _busy ? null : _rescan,
          icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.refresh, color: Colors.white),
          label: const Text('Quét lại', style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white, fontSize: 15)),
        ),
      ),
      const SizedBox(height: 6),
      Text('Mở tab Đã giao hàng trên app Tài xế và cuộn hết danh sách. STN đọc thêm thẻ mới, kể cả ngày chuẩn nếu anh mở Thông tin nhiệm vụ.', style: TextStyle(fontSize: 12, color: Colors.grey.shade700, height: 1.35)),
      _step(1, 'So mã trip', 'Khớp / thiếu / gõ sai / trùng', done: r.canXemMa == 0 && tripsTrungMa(_trips).isEmpty),
      ..._dupGroup(),
      _group('Thiếu trong sổ', r.thieu.length, _kRed, const Color(0xFFFFEBEE), Icons.add_circle_outline, [for (final s in r.thieu) _thieuCard(s)]),
      _group('Mã trong sổ có thể gõ sai', r.goSai.length, _kAmber, const Color(0xFFFFF8E1), Icons.spellcheck, [for (final p in r.goSai) _goSaiCard(p)]),
      _group('Khớp', r.khop.length, _kGreen, const Color(0xFFE8F5E9), Icons.check_circle, [for (final p in r.khop) _khopLine(p)]),
      _group('Sổ có, SPX chưa thấy', r.soChuaThay.length, Colors.blueGrey, const Color(0xFFE3F2FD), Icons.swipe_vertical, [for (final t in r.soChuaThay) _soCard(t)]),
      if (r.fromDate != null && (r.soChuaThay.isNotEmpty || r.chuaQuetToi.isNotEmpty))
        Container(
          key: const ValueKey('dc-chua-quet-toi'),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFE3F2FD), borderRadius: BorderRadius.circular(10)),
          child: Text(
            [
              'Chỉ so trong khoảng đã quét ${_dm(r.fromDate!)}–${_dm(r.toDate!)}.',
              if (r.cuonToiNgay != null) 'Cuộn tiếp tới ngày ${_dm(r.cuonToiNgay!)} để đối chiếu ${r.chuaQuetToiTruoc.length} chuyến còn lại.',
              if (r.chuaQuetToiSau.isNotEmpty) '${r.chuaQuetToiSau.length} chuyến sau ${_dm(r.toDate!)}: kéo lên đầu tab Đã giao hàng rồi bấm Quét lại.',
              if (r.soChuaThay.isNotEmpty) '"Sổ có, SPX chưa thấy" chỉ để tham khảo: app Tài xế đôi khi thiếu 1–2 chuyến so với sổ, không phải lỗi. Tiền thiếu thì xem Check tiền công ty.',
            ].join('\n'),
            style: const TextStyle(fontSize: 12, height: 1.35),
          ),
        ),
      ..._diffGroups(r),
      _step(2, 'Đồng bộ ngày', 'Chỉ sửa ngày theo app tài xế (chấm công). Giờ, nơi đi/đến tính sau.', done: r.saiNgay.isEmpty),
      if (proposeAll(r).isNotEmpty) ...[
        const SizedBox(height: 10),
        SizedBox(
          height: 44,
          child: OutlinedButton.icon(
            key: const ValueKey('dc-sync-all'),
            style: OutlinedButton.styleFrom(foregroundColor: _kBlue, side: const BorderSide(color: _kBlue), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: () => _sync(proposeAll(r), all: true),
            icon: const Icon(Icons.sync),
            label: Text('Đồng bộ ngày tất cả theo app tài xế (${proposeAll(r).length})', style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      ],
      const SizedBox(height: 8),
      if (_monthSyncs().isNotEmpty)
        _group('Đã đồng bộ', _monthSyncs().length, _kGreen, const Color(0xFFE8F5E9), Icons.sync_alt, [
          if (_monthSyncs().where((e) => e.batch == _monthSyncs().first.batch).length > 1)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => _undoBatch(_monthSyncs().first.batch), child: const Text('Hoàn tác lần đồng bộ gần nhất')),
            ),
          for (final l in _monthSyncs()) _syncLogCard(l),
        ]),
      _group('Khớp mã, sai ngày', r.saiNgay.length + r.fixed.length, _kAmber, const Color(0xFFFFF3E0), Icons.event_busy, [
        for (final f in r.fixed) _fixedCard(f),
        for (final p in r.saiNgay) _saiCard(p),
      ]),
      _step(3, 'So tiền công ty', 'Xem công ty trả thiếu hay lệch trip nào', done: false),
      _checkTienButton(ready: r.canXemMa == 0 && tripsTrungMa(_trips).isEmpty && r.saiNgay.isEmpty),
      const SizedBox(height: 6),
      Text('Nút Thêm đưa chuyến vào Chuyến chờ để anh chọn giá rồi lưu, với mã trip, ngày chuẩn và hành trình lấy từ thẻ SPX.', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600, height: 1.35)),
    ];
  }

  Widget _group(String title, int n, Color color, Color bg, IconData icon, List<Widget> kids) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey('dc-$title'),
          initiallyExpanded: title != 'Khớp' && n > 0 && n <= 10,
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.only(bottom: 4),
          backgroundColor: bg,
          collapsedBackgroundColor: bg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: color.withValues(alpha: .25))),
          collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: color.withValues(alpha: .25))),
          leading: Icon(icon, color: color),
          title: Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: color)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              constraints: const BoxConstraints(minWidth: 26),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(11)),
              alignment: Alignment.center,
              child: Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
            ),
            Icon(Icons.expand_more, color: color),
          ]),
          children: kids.isEmpty ? [const SizedBox(height: 4)] : kids,
        ),
      ),
    );
  }

  Widget _chip(String t, {Color color = _kRed}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
        child: Text(t, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13)),
      );

  Widget _badge(String t, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
        child: Text(t, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 11)),
      );

  String _doneText(SpxScan s) => s.confirmed
      ? 'Đã giao hàng ${s.doneTime == null || s.doneTime!.isEmpty ? '' : '${s.doneTime} '}${_dm(s.doneDate!)}'
      : 'Ngày trên thẻ ${_dm(s.cardDate)}${s.effectiveDate != s.cardDate ? ' (qua đêm → ${_dm(s.effectiveDate)})' : ''} · chưa xác nhận';

  Widget _card({required Widget child, Color border = const Color(0xFFE0E0E0)}) => Card(
        margin: const EdgeInsets.fromLTRB(8, 4, 8, 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: border)),
        child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 10, 10), child: child),
      );

  Widget _thieuCard(SpxScan s) {
    return _card(
      border: const Color(0xFFFFCDD2),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [_chip(_dm(s.effectiveDate)), const SizedBox(width: 6), Expanded(child: Text(s.code, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)))]),
            const SizedBox(height: 4),
            Text(s.routeText, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 2),
            Text(_doneText(s), style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
            if (_r?.goiYKhongMa[s.code] != null) ...[
              const SizedBox(height: 6),
              Text('Có thể là chuyến ${_dm(_r!.goiYKhongMa[s.code]!.date)} ${_r!.goiYKhongMa[s.code]!.fromText} > ${_r!.goiYKhongMa[s.code]!.toText} trong sổ chưa ghi mã.', style: const TextStyle(fontSize: 12, color: _kBlue, fontWeight: FontWeight.w600)),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: _kBlue, padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                onPressed: () {
                  final x = proposeSync(s, _r!.goiYKhongMa[s.code]!);
                  if (x != null) _sync([x]);
                },
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('Điền mã theo SPX'),
              ),
            ],
          ]),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _kRed, visualDensity: VisualDensity.compact),
          onPressed: () => _add(s),
          child: const Text('Thêm'),
        ),
      ]),
    );
  }

  Widget _step(int n, String title, String sub, {required bool done}) => Padding(
        key: ValueKey('dc-step-$n'),
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
        child: Row(children: [
          CircleAvatar(radius: 13, backgroundColor: done ? _kGreen : _kRed, child: done ? const Icon(Icons.check, size: 16, color: Colors.white) : Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13))),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Bước $n · $title', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            Text(sub, style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          ])),
        ]),
      );

  Widget _checkTienButton({required bool ready}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 46,
            child: ready
                ? FilledButton.icon(
                    key: const ValueKey('dc-check-tien'),
                    style: FilledButton.styleFrom(backgroundColor: _kGreen, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                    onPressed: widget.onOpenCheckTien,
                    icon: const Icon(Icons.payments_outlined, color: Colors.white),
                    label: const Text('So tiền với công ty', style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
                  )
                : OutlinedButton.icon(
                    key: const ValueKey('dc-check-tien'),
                    style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                    onPressed: widget.onOpenCheckTien,
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('So tiền với công ty'),
                  ),
          ),
          if (!ready) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Nên xong Bước 1 và 2 trước để so tiền cho chuẩn.', style: TextStyle(fontSize: 12, color: Colors.grey.shade700))),
        ]),
      );

  List<Widget> _dupGroup() => [
        if (tripsTrungMa(_trips).isNotEmpty)
        _group('Chuyến trùng mã trong sổ', tripsTrungMa(_trips).length, _kRed, const Color(0xFFFCE4EC), Icons.content_copy, [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: Text('Cùng một mã trip ghi nhiều lần. Nếu là chuyến nhập trùng thì xoá bớt; nếu là 2 chuyến khác nhau thì sửa mã của một chuyến theo SPX. App không tự xoá.', style: TextStyle(fontSize: 12, color: Colors.grey.shade800, height: 1.35)),
          ),
          for (final g in tripsTrungMa(_trips)) _dupCard(g),
        ]),
      ];

  Widget _dupCard(List<Trip> g) => _card(
        border: const Color(0xFFF8BBD0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tripCodeOf(g.first.note) ?? '', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
          for (final t in g)
            Row(children: [
              _chip(_dm(t.date), color: _kRed),
              const SizedBox(width: 6),
              Expanded(child: Text('${t.fromText} > ${t.toText} · ${t.price}đ', style: const TextStyle(fontSize: 13))),
              TextButton(key: ValueKey('dc-dup-del-${t.id}'), onPressed: t.id == null ? null : () => _deleteDup(t), child: const Text('Xoá')),
            ]),
        ]),
      );

  Future<void> _deleteDup(Trip t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Xoá chuyến trùng mã?'),
        content: Text('${tripCodeOf(t.note) ?? ''}\n${_dm(t.date)} · ${t.fromText} > ${t.toText} · ${t.price}đ\nChuyến còn lại giữ nguyên. Có thể Hoàn tác ngay sau khi xoá.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('HUỶ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('XOÁ')),
        ],
      ),
    );
    if (ok != true) return;
    final copy = Trip(id: t.id, date: t.date, route: t.route, from: List.of(t.from), to: List.of(t.to), bandId: t.bandId, price: t.price, note: t.note, vehicle: t.vehicle);
    await _src.deleteTrip(t.id!);
    await _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content: Text('Đã xoá chuyến ${_dm(copy.date)}'),
      action: SnackBarAction(label: 'Hoàn tác', onPressed: () async {
        await _src.restoreTrip(copy);
        await _reload();
      }),
    ));
  }

  Widget _goSaiCard(DoiChieuPair p) {
    final soCode = tripCodeOf(p.trip.note) ?? '';
    return _card(
      border: const Color(0xFFFFE082),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [_chip(_dm(p.scan.effectiveDate), color: _kAmber), const SizedBox(width: 6), Expanded(child: Text(p.scan.routeText, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)))]),
        const SizedBox(height: 6),
        Text('Sổ: $soCode (${_dm(p.trip.date)})', style: const TextStyle(fontSize: 13)),
        Text('SPX: ${p.scan.code}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _kGreen)),
        const SizedBox(height: 2),
        Text('Lệch 1 ký tự. Nếu đúng là gõ nhầm thì sửa theo SPX; nếu là 2 chuyến khác nhau thì bấm Thêm.', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => _add(p.scan), child: const Text('Thêm')),
          const SizedBox(width: 6),
          FilledButton(
            key: ValueKey('dc-fix-code-${p.scan.code}'),
            style: FilledButton.styleFrom(backgroundColor: _kAmber, visualDensity: VisualDensity.compact),
            onPressed: () {
              final x = proposeCodeFix(p.scan, p.trip);
              if (x != null) _sync([x], title: 'Sửa mã trong sổ theo SPX?');
            },
            child: const Text('Sửa mã theo SPX'),
          ),
        ]),
      ]),
    );
  }

  Future<void> _add(SpxScan s) async {
    final ok = await _src.addPending(s);
    if (!mounted) return;
    if (!ok) {
      _snack('Mã ${s.code} đã có trong sổ');
      await _reload();
      return;
    }
    await Navigator.push(context, MaterialPageRoute(builder: (_) => PendingTripsPage(vehicle: widget.vehicle)));
    await _reload();
  }

  Widget _saiCard(DoiChieuPair p) {
    final s = p.scan, t = p.trip;
    final eff = s.effectiveDate;
    return _card(
      border: const Color(0xFFFFE0B2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _chip('${_dm(t.date)} > ${_dm(eff)}', color: _kAmber),
          const SizedBox(width: 6),
          Expanded(child: Text(s.code, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
          if (!s.confirmed) _badge('Chưa xác nhận', _kAmber),
        ]),
        const SizedBox(height: 4),
        Text(_doneText(s), style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Column(children: [
            Text('Ngày trong sổ', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
            Text(_dm(t.date), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ])),
          Icon(Icons.arrow_forward, color: Colors.grey.shade500, size: 18),
          Expanded(child: Column(children: [
            Text(s.confirmed ? 'SPX (ngày chuẩn)' : 'Thẻ SPX', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
            Text('${_dm(eff)}${s.confirmed && (s.doneTime ?? '').isNotEmpty ? ' · ${s.doneTime}' : ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: _kRed)),
          ])),
        ]),
        if (!s.confirmed) ...[
          const SizedBox(height: 6),
          const Text('Chưa mở Thông tin nhiệm vụ — ngày lấy từ thẻ. Bấm vào chuyến trên SPX để lấy ngày chuẩn.', style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: _kAmber)),
        ],
        Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _kAmber, visualDensity: VisualDensity.compact),
            onPressed: t.id == null ? null : () => _fix(p),
            child: const Text('Sửa ngày'),
          ),
        ]),
      ]),
    );
  }

  Future<void> _fix(DoiChieuPair p) async {
    final eff = p.scan.effectiveDate;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sửa ngày trong sổ?'),
        content: Text('${p.scan.code}\nĐổi ngày ${_dm(p.trip.date)} thành ${_dm(eff)}${p.scan.confirmed ? '' : ' (ngày lấy từ thẻ, chưa xác nhận)'}.\nCó thể Hoàn tác.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('HUỶ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('SỬA NGÀY')),
        ],
      ),
    );
    if (ok != true) return;
    final f = await _src.fixDate(p.trip.id!, eff, p.scan.code);
    await _reload();
    if (mounted) _snack(f == null ? 'Không đổi được ngày' : 'Đã đổi ngày ${_dm(f.oldDate)} → ${_dm(f.newDate)}');
  }

  List<TripSyncLog> _monthSyncs() {
    final m = _ym(_month);
    return [for (final l in _syncs) if (!l.undone && (normYmd(l.change.newDate).startsWith(m) || normYmd(l.change.oldDate).startsWith(m))) l];
  }

  Future<void> _sync(List<TripSync> changes, {bool all = false, String? title}) async {
    if (changes.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title ?? (all ? 'Đồng bộ ${changes.length} chuyến theo app tài xế?' : 'Đồng bộ theo app tài xế?')),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(shrinkWrap: true, children: [
            for (final x in changes) ...[
              Text(x.code, style: const TextStyle(fontWeight: FontWeight.w700)),
              for (final d in x.diffLines()) Padding(padding: const EdgeInsets.only(left: 8, top: 2), child: Text(d, style: const TextStyle(fontSize: 13))),
              const SizedBox(height: 8),
            ],
            const Text('Giá tiền giữ nguyên. Có thể Hoàn tác.', style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: _kGreen)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('HUỶ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('ĐỒNG BỘ')),
        ],
      ),
    );
    if (ok != true) return;
    final batch = await _src.applySync(changes);
    await _reload();
    if (mounted) _snack(batch == null ? 'Không đồng bộ được (chuyến đã đổi trước đó)' : 'Đã đồng bộ ${changes.length} chuyến. Có thể Hoàn tác.');
  }

  Future<void> _undoBatch(String batch) async {
    final n = await _src.undoBatch(batch);
    await _reload();
    if (mounted) _snack('Đã hoàn tác $n chuyến');
  }

  Widget _syncLogCard(TripSyncLog l) => _card(
        border: const Color(0xFFA5D6A7),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _chip(_dm(l.change.newDate), color: _kGreen),
            const SizedBox(width: 6),
            Expanded(child: Text(l.code, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
            _badge('Đã đồng bộ', _kGreen),
          ]),
          const SizedBox(height: 4),
          for (final d in l.change.diffLines()) Text(d, style: const TextStyle(fontSize: 12)),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: _kGreen, visualDensity: VisualDensity.compact),
              onPressed: () async {
                final ok = await _src.undoSync(l.id);
                await _reload();
                if (mounted) _snack(ok ? 'Đã hoàn tác' : 'Chuyến đã đổi tay sau đó, giữ nguyên');
              },
              child: const Text('Hoàn tác'),
            ),
          ),
        ]),
      );

  Widget _fixedCard(DoiChieuFixed x) {
    final f = x.fix;
    return _card(
      border: const Color(0xFFA5D6A7),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _chip(_dm(f.newDate)),
          const SizedBox(width: 6),
          Expanded(child: Text(f.code, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
          _badge('Đã sửa', _kGreen),
        ]),
        if (x.scan != null) ...[
          const SizedBox(height: 4),
          Text(_doneText(x.scan!), style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        ],
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Column(children: [
            Text('Sổ (trước khi sửa)', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
            Text(_dm(f.oldDate), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ])),
          Icon(Icons.arrow_forward, color: Colors.grey.shade500, size: 18),
          Expanded(child: Column(children: [
            Text('Sổ bây giờ', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
            Text(_dm(f.newDate), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: _kRed)),
          ])),
        ]),
        const SizedBox(height: 4),
        Text('Đã đổi ngày trong sổ thành ${_dm(f.newDate)}. Có thể Hoàn tác.', style: const TextStyle(fontSize: 12, color: _kGreen, fontWeight: FontWeight.w700)),
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: _kGreen, visualDensity: VisualDensity.compact),
            onPressed: f.id == null ? null : () => _undo(f),
            child: const Text('Hoàn tác'),
          ),
        ),
      ]),
    );
  }

  Future<void> _undo(DateFix f) async {
    final ok = await _src.undo(f.id!);
    await _reload();
    if (mounted) _snack(ok ? 'Đã trả lại ngày ${_dm(f.oldDate)}' : 'Chuyến đã đổi tay sau đó, giữ nguyên ngày hiện tại');
  }

  Widget _soCard(Trip t) => _card(
        border: const Color(0xFFBBDEFB),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [_chip(_dm(t.date), color: _kBlue), const SizedBox(width: 6), Expanded(child: Text(tripCodeOf(t.note) ?? t.note, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)))]),
          const SizedBox(height: 4),
          Text('${t.fromText} > ${t.toText}', style: const TextStyle(fontSize: 13.5)),
        ]),
      );

  Widget _khopLine(DoiChieuPair p) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
        child: Row(children: [
          SizedBox(width: 46, child: Text(_dm(p.scan.effectiveDate), style: const TextStyle(fontWeight: FontWeight.w700, color: _kGreen))),
          Expanded(child: Text(p.scan.code, style: const TextStyle(fontSize: 13))),
          if (!p.scan.confirmed) Text('theo thẻ', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
        ]),
      );

  static final _money = NumberFormat('#,##0', 'vi_VN');

  List<Widget> _diffGroups(DoiChieuResult r) {
    final d = diffLists(r);
    return [
      _diffGroup('so', 'Sổ có, Đã giao không có', d.soCo, Colors.blueGrey, const Color(0xFFECEFF1), Icons.menu_book),
      _diffGroup('dg', 'Đã giao có, Sổ không có', d.daGiaoCo, _kRed, const Color(0xFFFFF5F5), Icons.local_shipping),
    ];
  }

  Widget _diffGroup(String side, String title, List<DiffRow> rows, Color color, Color bg, IconData icon) {
    final visible = [for (final x in rows) if (!_hidden.contains('$side|${x.code}')) x];
    final hidden = rows.length - visible.length;
    return _group(title, rows.length, color, bg, icon, [
      if (hidden > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
          child: Row(children: [
            Expanded(child: Text('Đã dò xong $hidden chuyến', style: TextStyle(fontSize: 12, color: Colors.grey.shade700))),
            TextButton(
              onPressed: () => setState(() => _hidden.removeWhere((k) => k.startsWith('$side|'))),
              child: const Text('Hiện lại'),
            ),
          ]),
        ),
      for (final x in visible) _diffRow(side, x, color),
    ]);
  }

  Widget _diffRow(String side, DiffRow x, Color color) {
    final route = '${x.from.isEmpty ? '?' : x.from} → ${x.to.isEmpty ? '?' : x.to}';
    return Card(
      key: ValueKey('dc-diff-$side-${x.code}'),
      margin: const EdgeInsets.fromLTRB(8, 3, 8, 3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: color.withValues(alpha: .25))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                _chip(x.date.isEmpty ? '?' : _dm(x.date), color: color),
                const SizedBox(width: 6),
                Expanded(child: Text(x.code, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
              ]),
              const SizedBox(height: 3),
              Text(route, style: const TextStyle(fontSize: 13)),
              Text(
                [x.price == null ? 'Chưa có trong sổ' : '${_money.format(x.price)} đ', if (x.hint.isNotEmpty) x.hint].join(' · '),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
            ]),
          ),
          IconButton(
            key: ValueKey('dc-copy-$side-${x.code}'),
            tooltip: 'Copy mã trip',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.copy, size: 20),
            onPressed: x.code.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: x.code));
                    if (!mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(content: Text('Đã copy ${x.code}'), duration: const Duration(milliseconds: 1200)));
                  },
          ),
          IconButton(
            key: ValueKey('dc-hide-$side-${x.code}'),
            tooltip: 'Đã dò xong, ẩn',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close, size: 20, color: Colors.grey.shade600),
            onPressed: () => setState(() => _hidden.add('$side|${x.code}')),
          ),
        ]),
      ),
    );
  }

  Widget _statsCard(DoiChieuResult r) {
    final st = scanStats(r, _trips);
    Widget cell(String key, String label, int n, Color c) => Expanded(
          child: Column(children: [
            Text('$n', key: ValueKey('dc-stat-$key'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: c)),
            Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.grey.shade700, height: 1.2)),
          ]),
        );
    return Container(
      key: const ValueKey('dc-stats'),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.grey.shade300)),
      child: Column(children: [
        Text(st.from == null ? 'Thống kê' : 'Thống kê ${_dm(st.from!)}–${_dm(st.to!)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        const SizedBox(height: 8),
        Row(children: [
          cell('spx', 'App Tài xế\nquét được', st.spx, _kRed),
          cell('so', 'STN\nđã lưu', st.so, _kBlue),
          cell('khop', 'Khớp mã', st.khopMa, _kGreen),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          cell('so-only', 'Sổ có,\nĐã giao không', st.soOnly, Colors.blueGrey),
          cell('dg-only', 'Đã giao có,\nSổ không', st.daGiaoOnly, _kAmber),
          const Expanded(child: SizedBox()),
        ]),
      ]),
    );
  }
}
