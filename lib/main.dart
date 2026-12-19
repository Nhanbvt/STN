import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'hubs.dart';
import 'phones.dart';
import 'about.dart';
import 'phone_seed.dart';
import 'updater.dart';
import 'db.dart';
import 'hub_sync.dart';
import 'contact_upload.dart';
import 'auto_backup.dart';
import 'app_theme.dart';
import 'pill_nav.dart';
import 'sync_trips.dart';
import 'place_search.dart';
import 'holidays.dart';
import 'op_calendar.dart';
import 'spx_capture.dart';
import 'spx_settings.dart';
import 'spx_pending.dart';
import 'check_tien_page.dart';
import 'doi_chieu.dart';
import 'doi_chieu_page.dart';
import 'text_fold.dart';

const kRed = Color(0xFFB8470A);
const kOrange = Color(0xFFFF7043);
final money = NumberFormat('#,###', 'vi_VN');
String vnd(num v) => '${money.format(v.round())} đ';
String ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
/// Ẩn/hiện số tiền (lưu trong settings, dùng chung toàn app).
final hideMoney = ValueNotifier<bool>(false);
String vndH(num v) => hideMoney.value ? '********' : vnd(v);
Future<void> toggleHide() async { hideMoney.value = !hideMoney.value; await DB.set('hide_money', hideMoney.value ? '1' : '0'); }
Widget eyeBtn({Color? color, double size = 18}) => ValueListenableBuilder<bool>(valueListenable: hideMoney, builder: (_, h, __) => InkWell(onTap: toggleHide, child: Padding(padding: const EdgeInsets.all(2), child: Icon(h ? Icons.visibility_off : Icons.visibility, size: size, color: color))));

String fmtNum(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// Khung gộp chuyến theo mức giá. [light] = chữ trắng (header trang chủ).
Widget tripsByPricePanel(List<Trip> trips, {bool light = false}) {
  final groups = tripsByPrice(trips);
  if (groups.isEmpty) return const SizedBox.shrink();
  final totalCount = groups.fold<int>(0, (s, g) => s + g.count);
  final totalMoney = groups.fold<int>(0, (s, g) => s + g.money);
  final titleStyle = TextStyle(fontWeight: FontWeight.w600, fontSize: light ? 12 : 14, color: light ? Colors.white70 : Colors.black87);
  final rowStyle = TextStyle(fontSize: light ? 12 : 14, color: light ? Colors.white : Colors.black87);
  final totalStyle = TextStyle(fontWeight: FontWeight.bold, fontSize: light ? 13 : 15, color: light ? Colors.white : kRed);
  Widget line(String left, String mid, String right, TextStyle style) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(left, style: style, maxLines: 1, softWrap: false))),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(mid, style: style, maxLines: 1, softWrap: false)),
          Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text(right, style: style, maxLines: 1, softWrap: false))),
        ]),
      );
  return Padding(
    padding: EdgeInsets.only(top: light ? 8 : 4, bottom: light ? 0 : 4),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Chuyến theo mức giá', style: titleStyle),
      const SizedBox(height: 4),
      for (final g in groups) line(vndH(g.price), '× ${g.count} chuyến', '= ${vndH(g.money)}', rowStyle),
      const SizedBox(height: 2),
      line('Tổng', '$totalCount chuyến', '= ${vndH(totalMoney)}', totalStyle),
    ]),
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DB.init();
  hideMoney.value = await DB.get('hide_money') == '1';
  await SpxCapture.instance.start();
  try { await ingestSpxCaptures(); } catch (_) {}
  try { await SpxCapture.instance.syncKnownCodes(); } catch (_) {}
  try { await DB.seedHubs(); } catch (_) {}
  try { await DB.syncPhones(phoneSeed); } catch (_) {}
  syncHubData();
  autoBackup();
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Sổ Thu Nhập',
    theme: buildAppTheme(),
    home: const Home(),
  ));
}

class Home extends StatefulWidget {
  const Home({
    super.key,
    this.debugSkipLoad = false,
    this.debugPendingCount,
    this.debugSpxEnabled,
    this.debugName,
    this.debugDriverId,
    this.debugVehicle,
    this.debugMonth,
    this.debugTrips,
  });
  /// Dùng trong test/ảnh: không đọc DB, không gọi mạng.
  final bool debugSkipLoad;
  final int? debugPendingCount;
  final bool? debugSpxEnabled;
  final String? debugName, debugDriverId, debugVehicle;
  final DateTime? debugMonth;
  final List<Trip>? debugTrips;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState st) { if (st == AppLifecycleState.paused || st == AppLifecycleState.resumed) autoBackup(); if (st == AppLifecycleState.resumed) { uploadContacts(); syncHubData().then((_) => _flushHubNotice()); ingestSpxCaptures().then((_) { if (mounted) load(); }); } }
  void _flushHubNotice() {
    final n = pendingHubPhoneNotice;
    if (n == null || !mounted) return;
    pendingHubPhoneNotice = null;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(n)));
  }
  void _onHide() { if (mounted) setState(() {}); }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); hideMoney.removeListener(_onHide); _scroll.dispose(); _qc.dispose(); _bq.dispose(); _bqFocus.dispose(); super.dispose(); }
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  List<Trip> all = [];
  Map<String, bool> hol = {};
  Map<String, String> hubRegion = {};
  String q = '', name = '', driverId = '', vehicle = vehicles[0];
  int pendingCount = 0;
  bool spxEnabled = false;
  int dcScanned = 0, dcNeed = 0, dupCodes = 0;

  // Thu gọn khung cam khi vuốt danh sách lên.
  final _scroll = ScrollController();
  final _headerKey = GlobalKey(), _entriesKey = GlobalKey(), _barKey = GlobalKey();
  final _qc = TextEditingController(), _bq = TextEditingController();
  final _bqFocus = FocusNode();
  bool _collapsed = false, _barSearch = false;

  void _onScroll() {
    if (!mounted || !_scroll.hasClients) return;
    final h = _headerKey.currentContext?.size?.height ?? 0;
    final barH = MediaQuery.of(context).padding.top + 52;
    final c = h > 0 && _scroll.offset > h - barH;
    if (c != _collapsed) setState(() => _collapsed = c);
  }

  void _expandHeader() {
    if (_barSearch) setState(() { _barSearch = false; _bqFocus.unfocus(); });
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  /// Một ô tìm chung cho ô dưới khung cam và ô trên thanh mỏng.
  void _setQuery(String v) {
    if (_qc.text != v) _qc.text = v;
    if (_bq.text != v) _bq.text = v;
    setState(() => q = v);
    if (_barSearch) WidgetsBinding.instance.addPostFrameCallback((_) => _showListTop());
  }

  /// Đang tìm trên thanh mỏng: đưa đầu danh sách kết quả lên ngay dưới thanh.
  void _showListTop() {
    if (!mounted || !_scroll.hasClients) return;
    final h = _headerKey.currentContext?.size?.height ?? 0;
    final e = _entriesKey.currentContext?.size?.height ?? 0;
    final b = _barKey.currentContext?.size?.height ?? 0;
    final target = (h + e - b).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.jumpTo(target);
  }

  bool get _showDoiChieu => Platform.isAndroid || widget.debugSpxEnabled == true;
  bool get _showSpxEntry => pendingCount > 0 || spxEnabled || widget.debugSpxEnabled == true || Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    if (widget.debugSkipLoad) {
      pendingCount = widget.debugPendingCount ?? 0;
      spxEnabled = widget.debugSpxEnabled ?? false;
      name = widget.debugName ?? '';
      driverId = widget.debugDriverId ?? '';
      vehicle = widget.debugVehicle ?? vehicles[0];
      month = widget.debugMonth ?? month;
      all = widget.debugTrips ?? const [];
      return;
    }
    WidgetsBinding.instance.addObserver(this);
    uploadContacts();
    hideMoney.addListener(_onHide);
    load();
    SpxCapture.instance.events.listen((e) {
      if (e == 'pending' && mounted) {
        if (SpxCapture.instance.isIOS) { _onIosCapture(); } else { _openPending(); }
      } else if (e == 'doichieu' && mounted) {
        _openDoiChieu();
      } else if (mounted) {
        load();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) { checkForUpdate(context, silent: true); _flushHubNotice(); _openPendingIfLaunched(); });
  }

  Future<void> load() async {
    if (widget.debugSkipLoad) {
      pendingCount = widget.debugPendingCount ?? pendingCount;
      spxEnabled = widget.debugSpxEnabled ?? spxEnabled;
      if (mounted) setState(() {});
      return;
    }
    all = await DB.trips();
    hol = await DB.holidayOverrides();
    hubRegion = {for (final h in await DB.hubs()) '${h['name']}'.trim().toLowerCase(): '${h['region'] ?? ''}'};
    name = await DB.get('name'); driverId = await DB.get('driver_id'); vehicle = await DB.get('vehicle', vehicles[0]);
    try { await ingestSpxCaptures(); } catch (_) {}
    pendingCount = widget.debugPendingCount ?? await DB.pendingCount();
    try {
      final r = doiChieu(DateFormat('yyyy-MM').format(month), await DB.spxScans(), all, fixes: await DB.dateFixes());
      dcScanned = r.scanned.length;
      dcNeed = r.canXemMa;
      dupCodes = tripsTrungMa(all).length;
    } catch (_) {}
    spxEnabled = widget.debugSpxEnabled ?? await SpxCapture.instance.isEnabled();
    try { await SpxCapture.instance.syncKnownCodes(); } catch (_) {}
    try { await SpxCapture.instance.syncDoiChieu(); } catch (_) {}
    if (mounted) setState(() {});
  }

  List<Trip> get monthTrips => all.where((t) => normDate(t.date).startsWith(DateFormat('yyyy-MM').format(month))).toList();
  Payroll get payroll => Payroll.of(monthTrips, month: month, holidays: holidaysInMonth(month, hol), isNoiVung: (t) => tripIsNoiVung(t, hubRegion));

  @override
  Widget build(BuildContext context) {
    final mt = monthTrips;
    final p = payroll;
    final shown = mt.where((t) => foldContains('${t.note} ${t.fromText} ${t.toText}', q)).toList();
    final topPad = MediaQuery.of(context).padding.top;
    final showBar = _collapsed || _barSearch;
    return Scaffold(
      backgroundColor: kPaper,
      bottomNavigationBar: PillNav(
        onHome: () { if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut); },
        onStats: () => menu('stats'),
        onAdd: () => editTrip(null),
        onCheck: _openCheckTien,
        onCalendar: () => menu('cal'),
      ),
      body: Stack(children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) { WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll()); return false; },
          child: CustomScrollView(
            key: const ValueKey('home-scroll'),
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(child: KeyedSubtree(key: _headerKey, child: _header(p))),
              SliverToBoxAdapter(child: Column(key: _entriesKey, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (pendingCount > 0 || spxEnabled)
          Material(
            key: const ValueKey('spx-pending-entry'),
            color: pendingCount > 0 ? const Color(0xFFFCE9DC) : kPaperCard,
            child: InkWell(
              onTap: _openPending,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(children: [
                  Icon(Icons.playlist_add_check, color: pendingCount > 0 ? kRed : Colors.black54),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Chuyến chờ ($pendingCount)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: pendingCount > 0 ? kRed : Colors.black87))),
                  if (pendingCount > 0)
                    Container(
                      constraints: const BoxConstraints(minWidth: 22),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: const BoxDecoration(color: kRed, borderRadius: BorderRadius.all(Radius.circular(11))),
                      alignment: Alignment.center,
                      child: Text('$pendingCount', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right, color: pendingCount > 0 ? kRed : Colors.black45),
                ]),
              ),
            ),
          ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(controller: _qc, onChanged: _setQuery, decoration: InputDecoration(prefixIcon: const Icon(Icons.search), suffixIcon: q.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => _setQuery('')), hintText: 'Tìm mã trip, nơi đi, nơi đến...')),
                ),
              ])),
              if (shown.isEmpty)
                SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.symmetric(vertical: 40), child: Center(child: Text(q.isEmpty ? 'Chưa có chuyến nào' : 'Không có chuyến khớp "$q"'))))
              else
                SliverList(delegate: SliverChildBuilderDelegate((_, i) => _tripCard(shown[i]), childCount: shown.length)),
              // Chừa chỗ dưới cho nút +; khi đang tìm ở thanh mỏng thì chừa thêm một màn để thanh không bị bật mở lại.
              SliverToBoxAdapter(child: SizedBox(height: 90 + (_barSearch ? MediaQuery.of(context).size.height : 0))),
            ],
          ),
        ),
        Positioned(
          top: 0, left: 0, right: 0,
          child: IgnorePointer(
            ignoring: !showBar,
            child: AnimatedSlide(
              offset: showBar ? Offset.zero : const Offset(0, -1),
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              child: AnimatedOpacity(opacity: showBar ? 1 : 0, duration: const Duration(milliseconds: 200), child: _thinBar(p, topPad)),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _header(Payroll p) => Container(
    decoration: const BoxDecoration(color: kBrand),
    padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 8, 8, 16),
    child: DefaultTextStyle(
      style: const TextStyle(color: Colors.white),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Sổ Thu Nhập', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white))),
          PopupMenuButton<String>(icon: const Icon(Icons.more_vert, color: Colors.white), onSelected: menu, itemBuilder: (_) => [
            const PopupMenuItem(value: 'stats', child: Text('📊 Thống kê & Nhiên liệu')),
            const PopupMenuItem(value: 'fuel', child: Text('⛽ Cập nhật đổ xăng')),
            const PopupMenuItem(value: 'cal', child: Text('📅 Lịch vận hành')),
            const PopupMenuItem(value: 'hub', child: Text('📍 Vị trí Hub')),
            const PopupMenuItem(value: 'phone', child: Text('📞 Số ĐT Hub')),
            const PopupMenuItem(value: 'ghep', child: Text('⚙️ Cài đặt ghép chuyến')),
            const PopupMenuItem(value: 'bang', child: Text('💲 Bảng giá')),
            if (_showSpxEntry) PopupMenuItem(value: 'pending', child: Text(pendingCount > 0 ? '📋 Chuyến chờ xác nhận ($pendingCount)' : '📋 Chuyến chờ xác nhận')),
            if (Platform.isAndroid || widget.debugSpxEnabled == true) const PopupMenuItem(value: 'spx', child: Text('🚚 Tự lấy chuyến từ SPX')),
            const PopupMenuItem(value: 'checktien', child: Text('💰 Check tiền công ty')),
            if (_showDoiChieu) const PopupMenuItem(value: 'doichieu', child: Text('🔀 Đối chiếu SPX')),
            const PopupMenuItem(value: 'sync', child: Text('🔁 Đồng bộ 2 máy')),
            const PopupMenuItem(value: 'export', child: Text('📤 Xuất dữ liệu')),
            const PopupMenuItem(value: 'import', child: Text('📥 Nhập dữ liệu')),
            if (!Platform.isIOS) const PopupMenuItem(value: 'update', child: Text('🔄 Kiểm tra cập nhật')),
            const PopupMenuItem(value: 'about', child: Text('ℹ️ Thông tin App')),
          ]),
        ]),
        Row(children: [
          IconButton(onPressed: () => setState(() => month = DateTime(month.year, month.month - 1)), icon: const Icon(Icons.chevron_left, color: Colors.white)),
          Text('Tháng ${month.month}/${month.year}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white)),
          IconButton(onPressed: () => setState(() => month = DateTime(month.year, month.month + 1)), icon: const Icon(Icons.chevron_right, color: Colors.white)),
        ]),
        GestureDetector(onTap: editProfile, child: Text('👤 ${name.isEmpty ? 'Tên tài xế' : name}   ·   ID: ${driverId.isEmpty ? '---' : driverId}', style: const TextStyle(color: Colors.white))),
        const SizedBox(height: 4),
        GestureDetector(onTap: chooseVehicle, child: Text('🚐 $vehicle ▾', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
        const SizedBox(height: 10),
        Wrap(spacing: 18, runSpacing: 6, children: [
          stat('Số chuyến', hideMoney.value ? '****' : '${p.trips}'),
          stat('Ngày công', '${fmtNum(p.cong)}/${p.congChuan}'),
          stat('Tiền chuyến', vndH(p.tripMoney)),
          stat('Tiền công', vnd(p.luong)),
          if (p.congTangCa > 0) stat('Tăng ca (${fmtNum(p.congTangCa)} công x2)', vnd(p.tangCa)),
          if (p.congLeThem > 0) stat('Làm ngày lễ (+${fmtNum(p.congLeThem)} công)', vnd(p.tienLe)),
        ]),
        const SizedBox(height: 8),
        Center(child: Column(children: [
          Row(mainAxisSize: MainAxisSize.min, children: [const Text('TỔNG CỘNG', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kCream, letterSpacing: 1)), const SizedBox(width: 6), eyeBtn(color: Colors.white, size: 20)]),
          Text(vndH(p.tong), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: kCream)),
        ])),
      ]),
    ),
  );

  /// Thanh mỏng khi vuốt danh sách lên: tên, tháng, tổng cộng (theo mắt ẩn tiền), nút tìm. Bấm thanh để mở lại khung đầy đủ.
  Widget _thinBar(Payroll p, double topPad) => Material(
        key: const ValueKey('home-thin-bar'),
        elevation: 4,
        color: Colors.transparent,
        child: Container(
          key: _barKey,
          decoration: const BoxDecoration(color: kRedInk),
          padding: EdgeInsets.fromLTRB(14, topPad + 4, 4, 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                child: InkWell(
                  key: const ValueKey('home-thin-bar-tap'),
                  onTap: _expandHeader,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Flexible(child: Text('Sổ Thu Nhập · Tháng ${month.month.toString().padLeft(2, '0')}/${month.year}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15))),
                      const SizedBox(width: 8),
                      ValueListenableBuilder<bool>(valueListenable: hideMoney, builder: (_, __, ___) => Text(vndH(p.tong), key: const ValueKey('home-thin-total'), style: const TextStyle(color: kCream, fontWeight: FontWeight.bold, fontSize: 15))),
                    ]),
                  ),
                ),
              ),
              eyeBtn(color: Colors.white, size: 20),
              IconButton(
                key: const ValueKey('home-thin-search'),
                tooltip: 'Tìm chuyến',
                visualDensity: VisualDensity.compact,
                icon: Icon(_barSearch ? Icons.search_off : Icons.search, color: Colors.white),
                onPressed: () => setState(() {
                  _barSearch = !_barSearch;
                  if (_barSearch) { _bq.text = q; _bqFocus.requestFocus(); WidgetsBinding.instance.addPostFrameCallback((_) => _showListTop()); } else { _bqFocus.unfocus(); }
                }),
              ),
            ]),
            if (_barSearch)
              Padding(
                padding: const EdgeInsets.only(right: 10, bottom: 2),
                child: TextField(
                  key: const ValueKey('home-thin-search-field'),
                  controller: _bq,
                  focusNode: _bqFocus,
                  onChanged: _setQuery,
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    hintText: 'Mã trip, nơi đi, nơi đến...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: IconButton(key: const ValueKey('home-thin-search-clear'), icon: const Icon(Icons.close, size: 20), onPressed: () => _setQuery('')),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
          ]),
        ),
      );

  Widget _tripCard(Trip t) {
    return Card(elevation: 0, color: kPaperCard, shape: kCardShape, margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: InkWell(
      onTap: () => editTrip(t),
      onLongPress: () => deleteTrip(t),
      child: Padding(padding: const EdgeInsets.fromLTRB(10, 8, 0, 8), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: BoxDecoration(color: kOrange.withValues(alpha: .15), borderRadius: BorderRadius.circular(3)), child: Text(t.date.substring(5).split('-').reversed.join('/'), style: const TextStyle(color: kRed, fontWeight: FontWeight.bold, fontSize: 13))),
            const SizedBox(width: 6),
            Expanded(child: Text(t.note.isEmpty ? t.route : t.note, style: TextStyle(fontSize: 12, color: Colors.grey.shade600), softWrap: true)),
          ]),
          const SizedBox(height: 4),
          Text('${t.fromText} → ${t.toText}', softWrap: true, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87)),
        ])),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Padding(padding: const EdgeInsets.only(left: 4, right: 12), child: Text(hideMoney.value ? '****' : vnd(t.price), style: const TextStyle(color: kInk, fontWeight: FontWeight.w600, fontSize: 15, fontFamily: kFontSerif))),
          IconButton(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 36, minHeight: 32), iconSize: 20, icon: const Icon(Icons.delete_outline), onPressed: () => deleteTrip(t)),
        ]),
      ])),
    ));
  }

  Widget stat(String k, String v, {bool eye = false}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [Text(k, style: const TextStyle(color: kCream, fontSize: 12)), if (eye) ...[const SizedBox(width: 4), eyeBtn(color: Colors.white70, size: 16)]]),
        Text(v, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
      ]);

  Future<void> editProfile() async {
    final n = TextEditingController(text: name), i = TextEditingController(text: driverId);
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Thông tin tài xế'), content: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: n, decoration: const InputDecoration(labelText: 'Tên')),
      TextField(controller: i, decoration: const InputDecoration(labelText: 'ID')),
    ]), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('HUỶ')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('LƯU'))]));
    if (ok == true) { await DB.set('name', n.text); await DB.set('driver_id', i.text); load(); }
  }

  Future<void> chooseVehicle() async {
    final v = await showDialog<String>(context: context, builder: (c) => SimpleDialog(title: const Text('Chọn loại xe'), children: [
      for (final x in vehicles) SimpleDialogOption(onPressed: () => Navigator.pop(c, x), child: Text(x, style: TextStyle(fontWeight: x == vehicle ? FontWeight.bold : null))),
    ]));
    if (v != null) { await DB.set('vehicle', v); load(); }
  }

  Future<void> deleteTrip(Trip t) async {
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Xoá chuyến?'), content: Text('${t.fromText} → ${t.toText}'), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('HUỶ')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('XOÁ'))]));
    if (ok == true) {
      await deleteTripAndForget(t.id!);
      load();
    }
  }

  Future<void> editTrip(Trip? t) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => TripDialog(trip: t, vehicle: vehicle));
    if (saved == true) load();
  }

  Future<void> menu(String v) async {
    switch (v) {
      case 'stats': await Navigator.push(context, MaterialPageRoute(builder: (_) => StatsPage(trips: monthTrips, month: month, payroll: payroll)));
      case 'fuel': await showDialog(context: context, builder: (_) => const FuelDialog());
      case 'cal': await Navigator.push(context, MaterialPageRoute(builder: (_) => CalendarPage(trips: all, month: month, hubRegion: hubRegion)));
      case 'about': await showAppInfo(context);
      case 'update': await checkForUpdate(context, silent: false);
      case 'phone': await Navigator.push(context, MaterialPageRoute(builder: (_) => const PhonePage()));
      case 'hub': await Navigator.push(context, MaterialPageRoute(builder: (_) => const HubPage()));
      case 'ghep': await showDialog(context: context, builder: (_) => const GhepDialog());
      case 'bang': await Navigator.push(context, MaterialPageRoute(builder: (_) => const PricePage()));
      case 'pending': await _openPending();
      case 'spx': await Navigator.push(context, MaterialPageRoute(builder: (_) => const SpxSettingsPage()));
      case 'checktien': await _openCheckTien();
      case 'doichieu': await _openDoiChieu();
      case 'sync':
        snack('Đang đồng bộ...');
        final result = await syncTrips();
        if (!mounted) break;
        snack(result);
      case 'export':
        final f = File('${(await getTemporaryDirectory()).path}/so_thu_nhap_${ymd(DateTime.now())}.json');
        await f.writeAsString(const JsonEncoder.withIndent(' ').convert(await DB.exportAll()));
        await Share.shareXFiles([XFile(f.path)], text: 'Dữ liệu Sổ Thu Nhập');
      case 'import':
        final r = await FilePicker.pickFiles(type: FileType.any, withData: true);
        if (r == null) break;
        try {
          final bytes = r.files.single.bytes ?? await File(r.files.single.path!).readAsBytes();
          final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
          if (!mounted) break;
          final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Nhập dữ liệu'), content: Text('${DB.isOldFormat(data) ? 'File từ app cũ. ' : ''}${DB.isOldFormat(data) ? 'Chuyến mới sẽ được thêm vào, chuyến trùng mã trip sẽ bỏ qua.' : 'Toàn bộ dữ liệu hiện tại sẽ được thay bằng bản sao lưu.'} Tiếp tục?'), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('HUỶ')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('NHẬP'))]));
          if (ok != true) break;
          if (DB.isOldFormat(data)) {
            final msg = await DB.importOld(data);
            if (!mounted) break;
            await showDialog(context: context, builder: (c) => AlertDialog(title: const Text('Kết quả nhập'), content: SingleChildScrollView(child: Text(msg + (DB.lastDupCodes.isEmpty ? '' : '\n\nMã trip đã có (không thêm):\n${DB.lastDupCodes.join('\n')}'))), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))]));
          } else { await DB.importAll(data); snack('Đã nhập dữ liệu'); }
        } catch (e) { snack('Lỗi nhập: $e'); }
    }
    load();
  }

  Future<void> _openPending() async {
    // iOS: Phím tắt vừa gửi chữ vào hàng chờ, phân tích trước khi mở Chuyến chờ.
    try { await ingestSpxCaptures(); } catch (_) {}
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => PendingTripsPage(vehicle: vehicle)));
    if (mounted) load();
  }
  Future<void> _openCheckTien() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => CheckTienPage(
      vehicle: vehicle,
      onAddTrip: (ct) async {
        final draft = Trip(date: ct.date, route: routeTypes[0], from: [''], to: [''], note: ct.code, vehicle: vehicle, price: ct.feeRound);
        final saved = await showDialog<bool>(context: context, builder: (_) => TripDialog(trip: draft, vehicle: vehicle, asNew: true, suggestPrice: ct.feeRound));
        return saved == true;
      },
    )));
    if (mounted) load();
  }
  /// Đối chiếu SPX không cần mã kích hoạt (chỉ Check tiền công ty bị khoá).
  Future<void> _openDoiChieu() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => DoiChieuPage(vehicle: vehicle, initialMonth: month, onOpenCheckTien: _openCheckTien)));
    if (mounted) load();
  }
  /// iOS: Phím tắt vừa gửi ảnh/chữ. Tab Đã giao hàng → Đối chiếu (thiếu chuyến nào bấm Thêm), còn lại → Chuyến chờ.
  Future<void> _onIosCapture() async {
    try { await ingestSpxCaptures(); } catch (_) {}
    if (!mounted) return;
    if (lastSpxDelivered) { await _openDoiChieu(); return; }
    // Chuyến chưa có trong sổ thì bắt buộc đọc đủ điểm trước khi Lưu.
    try {
      final thieu = [for (final p in await DB.pendingTrips()) if (p.isIncomplete) p];
      if (thieu.isNotEmpty && mounted) {
        await showDialog(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Chưa đọc đủ trạm'),
            content: Text([
              for (final p in thieu) '${p.code}: còn thiếu ${p.missingCount} điểm',
              '',
              'Mở chuyến đó trong SPX (bấm vào thẻ để vào Thông tin nhiệm vụ), kéo cho thấy hết các trạm rồi chạm mặt sau lại.',
            ].join('\n')),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
          ),
        );
      }
    } catch (_) {}
    if (mounted) await _openPending();
  }
  Future<void> _openPendingIfLaunched() async {
    final a = await SpxCapture.instance.consumeLaunchAction();
    if (a == 'pending' && mounted) { if (SpxCapture.instance.isIOS) { await _onIosCapture(); } else { await _openPending(); } }
    if (a == 'doichieu' && mounted) await _openDoiChieu();
  }
  void snack(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
}

// ---------------- Thêm chuyến ----------------
class TripDialog extends StatefulWidget {
  final Trip? trip;
  final String vehicle;
  final bool asNew;
  final int? suggestPrice;
  const TripDialog({super.key, this.trip, required this.vehicle, this.asNew = false, this.suggestPrice});
  @override
  State<TripDialog> createState() => _TripDialogState();
}

class _TripDialogState extends State<TripDialog> {
  late TextEditingController date, note;
  late List<TextEditingController> from, to;
  late String route, vehicle;
  int? bandId;
  List<Band> bands = [];
  bool _loaded = false;
  PlaceIndex places = placeCache;
  final _fn = <TextEditingController, FocusNode>{};
  @override
  void dispose() { for (final f in _fn.values) { f.dispose(); } super.dispose(); }
  int gd = 30000, gn = 30000;

  @override
  void initState() {
    super.initState();
    final t = widget.trip;
    date = TextEditingController(text: t?.date ?? ymd(DateTime.now()));
    note = TextEditingController(text: t?.note ?? '');
    from = (t?.from ?? ['']).map((e) => TextEditingController(text: e)).toList();
    to = (t?.to ?? ['']).map((e) => TextEditingController(text: e)).toList();
    route = t?.route ?? routeTypes[0];
    vehicle = t?.vehicle ?? widget.vehicle;
    bandId = t?.bandId;
    () async {
      bands = await DB.bands();
      places = placeCache = PlaceIndex([...await DB.places(), ...(await DB.hubs()).map((h) => '${h['name']}')]);
      final g = await DB.ghep(); gd = g.$1; gn = g.$2;
      final sp = widget.suggestPrice;
      if (sp != null && bandId == null) {
        Band? hit = bands.where((b) => b.vehicle == vehicle && b.route == route && b.price == sp).firstOrNull;
        hit ??= bands.where((b) => b.vehicle == vehicle && b.price == sp).firstOrNull;
        hit ??= bands.where((b) => b.price == sp).firstOrNull;
        if (hit != null) { bandId = hit.id; route = hit.route; vehicle = hit.vehicle; }
      }
      _loaded = true;
      if (mounted) setState(() {});
    }();
  }

  List<Band> get options => bands.where((b) => b.vehicle == vehicle && b.route == route).toList();
  int get price {
    final b = options.where((b) => b.id == bandId).firstOrNull;
    final ef = from.where((c) => c.text.trim().isNotEmpty).length - 1, et = to.where((c) => c.text.trim().isNotEmpty).length - 1;
    return (b?.price ?? 0) + (ef < 0 ? 0 : ef) * gd + (et < 0 ? 0 : et) * gn;
  }

  Widget placeField(TextEditingController c, String label, VoidCallback? onRemove) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Expanded(child: RawAutocomplete<String>(
            textEditingController: c,
            focusNode: _fn.putIfAbsent(c, FocusNode.new),
            optionsBuilder: (v) => places.search(v.text),
            onSelected: (_) => setState(() {}),
            fieldViewBuilder: (ctx, ctl, fn, _) => TextField(controller: ctl, focusNode: fn, onChanged: (_) => setState(() {}), decoration: InputDecoration(hintText: label, isDense: true)),
            optionsViewBuilder: (ctx, onSel, opts) => Align(alignment: Alignment.topLeft, child: Material(elevation: 4, child: SizedBox(width: 250, height: 200, child: ListView(children: [for (final o in opts) ListTile(dense: true, title: Text(o), onTap: () => onSel(o))])))),
          )),
          if (onRemove != null) IconButton(icon: const Icon(Icons.remove_circle, color: kRed), onPressed: onRemove),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    // Giữ nguyên mức đã lưu: chỉ tự chọn lại khi bảng giá đã tải xong mà mức cũ không thuộc loại xe/hành trình đang chọn
    if (_loaded && !options.any((b) => b.id == bandId)) bandId = options.isEmpty ? null : options.first.id;
    Widget lab(String t) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t.toUpperCase(), style: const TextStyle(fontSize: 11, color: kInkFaint, letterSpacing: 0.7)));
    Widget seg() => Container(
      decoration: BoxDecoration(border: Border.all(color: kInk), borderRadius: BorderRadius.circular(4)),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        for (var i = 0; i < routeTypes.length; i++) Expanded(child: InkWell(
          onTap: () => setState(() => route = routeTypes[i]),
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: route == routeTypes[i] ? kInk : kPaperCard, border: i == 0 ? null : const Border(left: BorderSide(color: kInk))),
            child: Text(routeTypes[i], style: TextStyle(fontSize: 13, fontWeight: route == routeTypes[i] ? FontWeight.w600 : FontWeight.w400, color: route == routeTypes[i] ? kCream : kInk)),
          ),
        )),
      ]),
    );
    Future<void> save() async {

          if (from.first.text.trim().isEmpty || to.first.text.trim().isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nhập nơi đi và nơi đến')));
            return;
          }
          if (await DB.codeExists(note.text, exceptId: widget.trip?.id)) {
            if (!context.mounted) return;
            await showDialog(context: context, builder: (c) => AlertDialog(title: const Text('Trùng mã trip'), content: Text('Mã trip "${note.text.trim()}" đã có trong sổ. Chuyến này sẽ không được lưu thêm.'), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))]));
            return;
          }
          await DB.saveTrip(Trip(id: widget.trip?.id, date: date.text, route: route, vehicle: vehicle, from: from.map((c) => c.text.trim()).where((e) => e.isNotEmpty).toList(), to: to.map((c) => c.text.trim()).where((e) => e.isNotEmpty).toList(), bandId: bandId, note: note.text.trim()));
          if (context.mounted) Navigator.pop(context, true);
            }
    final isNew = (widget.trip == null || widget.asNew || widget.trip?.id == null);
    return Dialog.fullscreen(backgroundColor: kPaper, child: Scaffold(
      backgroundColor: kPaper,
      appBar: AppBar(leading: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)), title: Text(isNew ? 'Thêm chuyến' : 'Sửa chuyến')),
      body: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        lab('Ngày'),
        TextField(controller: date, readOnly: true, decoration: const InputDecoration(suffixIcon: Icon(Icons.calendar_month_outlined, color: kInkFaint)), onTap: () async {
          final d = await showDatePicker(context: context, initialDate: DateTime.tryParse(date.text) ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
          if (d != null) setState(() => date.text = ymd(d));
        }),
        const SizedBox(height: 16),
        lab('Loại tuyến'),
        seg(),
        const SizedBox(height: 16),
        lab('Điểm lấy hàng'),
        for (var i = 0; i < from.length; i++) placeField(from[i], i == 0 ? 'Nơi đi (điểm chính)' : 'Điểm đi ghép $i', i == 0 ? null : () => setState(() => from.removeAt(i))),
        TextButton(style: TextButton.styleFrom(alignment: Alignment.centerLeft, padding: EdgeInsets.zero, minimumSize: const Size(0, 44)), onPressed: () => setState(() => from.add(TextEditingController())), child: const Text('+ Thêm điểm ghép')),
        const SizedBox(height: 4),
        lab('Điểm giao hàng'),
        for (var i = 0; i < to.length; i++) placeField(to[i], i == 0 ? 'Nơi đến (điểm chính)' : 'Điểm đến ghép $i', i == 0 ? null : () => setState(() => to.removeAt(i))),
        TextButton(style: TextButton.styleFrom(alignment: Alignment.centerLeft, padding: EdgeInsets.zero, minimumSize: const Size(0, 44)), onPressed: () => setState(() => to.add(TextEditingController())), child: const Text('+ Thêm điểm ghép')),
        const SizedBox(height: 4),
        lab('Mức km'),
        DropdownButtonFormField<int>(value: bandId, isExpanded: true, items: [for (final b in options) DropdownMenuItem(value: b.id, child: Text('${b.label}: ${vnd(b.price)}${b.placeholder ? ' (tạm)' : ''}'))], onChanged: (v) => setState(() => bandId = v)),
        const SizedBox(height: 16),
        lab('Mã trip / ghi chú'),
        TextField(controller: note, style: const TextStyle(fontFamily: kFontMono, fontSize: 14)),
      ])),
      bottomNavigationBar: Container(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
        decoration: const BoxDecoration(color: kPaperCard, border: Border(top: BorderSide(color: kRule))),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text('Tạm tính', style: TextStyle(fontSize: 11, color: kInkFaint)),
            Text(vnd(price), style: const TextStyle(fontFamily: kFontSerif, fontSize: 24, fontWeight: FontWeight.w500, color: kInk)),
          ])),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 52), padding: const EdgeInsets.symmetric(horizontal: 28)), onPressed: save, child: const Text('Lưu chuyến', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
        ]),
      ),
    ));
  }
}

// ---------------- Ghép ----------------
class GhepDialog extends StatefulWidget {
  const GhepDialog({super.key});
  @override
  State<GhepDialog> createState() => _GhepDialogState();
}

class _GhepDialogState extends State<GhepDialog> {
  final di = TextEditingController(), den = TextEditingController();
  @override
  void initState() { super.initState(); DB.ghep().then((g) => setState(() { di.text = '${g.$1}'; den.text = '${g.$2}'; })); }
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Cài đặt giá ghép điểm'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: di, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Giá ghép điểm đi (đ)')),
          TextField(controller: den, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Giá ghép điểm đến (đ)')),
          const SizedBox(height: 8),
          const Text('Lưu xong sẽ tự tính lại tất cả chuyến đã lưu.', style: TextStyle(fontSize: 12, color: Colors.grey)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('HUỶ')),
          FilledButton(onPressed: () async {
            await DB.set('gia_ghep_di', '${int.tryParse(di.text) ?? 30000}');
            await DB.set('gia_ghep_den', '${int.tryParse(den.text) ?? 30000}');
            await DB.recomputeAll();
            if (context.mounted) Navigator.pop(context);
          }, child: const Text('LƯU')),
        ],
      );
}

// ---------------- Xăng ----------------
/// Kỳ xăng 26 tháng này → 25 tháng sau, chứa ngày d.
(DateTime, DateTime) fuelPeriod(DateTime d) {
  final start = d.day >= 26 ? DateTime(d.year, d.month, 26) : DateTime(d.year, d.month - 1, 26);
  return (start, DateTime(start.year, start.month + 1, 25));
}

class FuelDialog extends StatefulWidget {
  const FuelDialog({super.key});
  @override
  State<FuelDialog> createState() => _FuelDialogState();
}

class _FuelDialogState extends State<FuelDialog> {
  final date = TextEditingController(text: ymd(DateTime.now())), lit = TextEditingController(), km = TextEditingController();
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Cập nhật đổ xăng'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: date, readOnly: true, decoration: const InputDecoration(labelText: 'Ngày'), onTap: () async {
            final d = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
            if (d != null) setState(() => date.text = ymd(d));
          }),
          TextField(controller: lit, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Số lít')),
          TextField(controller: km, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Số km đã chạy')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('HUỶ')),
          FilledButton(onPressed: () async {
            final l = double.tryParse(lit.text.replaceAll(',', '.')), k = double.tryParse(km.text.replaceAll(',', '.'));
            if (l == null || k == null) return;
            await DB.saveFuel(Fuel(date: date.text, liters: l, km: k));
            if (context.mounted) Navigator.pop(context);
          }, child: const Text('LƯU')),
        ],
      );
}

// ---------------- Thống kê ----------------
class StatsPage extends StatefulWidget {
  final List<Trip> trips;
  final DateTime month;
  final Payroll payroll;
  const StatsPage({super.key, required this.trips, required this.month, required this.payroll});
  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  void _onHide() { if (mounted) setState(() {}); }
  @override
  void dispose() { hideMoney.removeListener(_onHide); super.dispose(); }
  List<Fuel> fuels = [];
  late DateTime periodStart = fuelPeriod(DateTime.now()).$1;
  @override
  void initState() { super.initState(); hideMoney.addListener(_onHide); load(); }
  Future<void> load() async { fuels = await DB.fuels(); setState(() {}); }

  @override
  Widget build(BuildContext context) {
    final p = widget.payroll;
    final (s, e) = fuelPeriod(periodStart);
    final inP = fuels.where((f) { final d = DateTime.parse(f.date); return !d.isBefore(s) && !d.isAfter(e); }).toList();
    final tl = inP.fold<double>(0, (a, f) => a + f.liters), tk = inP.fold<double>(0, (a, f) => a + f.km);
    final delta = tk * dinhMuc / 100 - tl;
    final df = DateFormat('dd/MM/yyyy');
        Widget row(String k, String v, {Color? c, bool last = false, double size = 17, FontWeight w = FontWeight.w500}) => Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: kRuleSoft))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Expanded(child: Text(k, style: const TextStyle(fontSize: 14, color: kInkSoft))),
        Text(v, style: TextStyle(fontFamily: kFontSerif, fontSize: size, fontWeight: w, color: c ?? kInk)),
      ]),
    );
    Widget paper(Widget child) => Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      decoration: BoxDecoration(color: kPaperCard, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFD9CFBB)), boxShadow: const [BoxShadow(color: Color(0xFFD9CFBB), offset: Offset(0, 2))]),
      child: child,
    );
    Widget mini(String k, String v) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(k, style: const TextStyle(fontSize: 11, color: kInkFaint)),
      Text(v, style: const TextStyle(fontFamily: kFontSerif, fontSize: 18, fontWeight: FontWeight.w500, color: kInk)),
    ]));
    return Scaffold(
      appBar: AppBar(title: const Text('Thống kê & Nhiên liệu'), actions: [Padding(padding: const EdgeInsets.only(right: 4), child: eyeBtn(color: kCream, size: 24))]),
      bottomNavigationBar: SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: FilledButton(
          onPressed: () async { await showDialog(context: context, builder: (_) => const FuelDialog()); load(); },
          child: const Text('Cập nhật đổ xăng', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        ),
      )),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        paper(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.only(bottom: 6),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kInk))),
            child: Text('Tháng ${widget.month.month} / ${widget.month.year}', style: const TextStyle(fontFamily: kFontSerif, fontSize: 20, fontWeight: FontWeight.w500, color: kRedInk)),
          ),
          row('Số ngày chạy', '${p.days}'),
          row('Số chuyến', hideMoney.value ? '****' : '${p.trips}'),
          row('Ngày công', '${fmtNum(p.cong)} / ${p.congChuan}'),
          if (p.ngayLe > 0) row('Ngày lễ (mặc định 1 công/ngày)', '${p.ngayLe}', c: kRedInk),
          row('Tiền chuyến', vndH(p.tripMoney), last: true),
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: kPaper, borderRadius: BorderRadius.circular(4)),
            child: tripsByPricePanel(widget.trips),
          ),
          Container(decoration: const BoxDecoration(border: Border(top: BorderSide(color: kRuleSoft))), child: row('Tiền công (${fmtNum(p.congThuong)} công × ${vnd(p.donGia)})', vnd(p.luong), last: true)),
          if (p.congTangCa > 0) row('Tăng ca (${fmtNum(p.congTangCa)} công x2)', vnd(p.tangCa), c: kRedInk),
          if (p.congLeThem > 0) row('Làm ngày lễ (+${fmtNum(p.congLeThem)} công)', vnd(p.tienLe), c: kRedInk),
          const SizedBox(height: 4),
          const Divider(height: 3, thickness: 1, color: kInk),
          const SizedBox(height: 3),
          const Divider(height: 1, thickness: 1, color: kInk),
          Padding(padding: const EdgeInsets.only(top: 10, bottom: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            const Expanded(child: Text('TỔNG', style: TextStyle(fontSize: 12, letterSpacing: 0.7, color: kInkFaint))),
            Text(vndH(p.tong), style: const TextStyle(fontFamily: kFontSerif, fontSize: 28, fontWeight: FontWeight.w500, color: kRedInk)),
          ])),
        ])),
        paper(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kInk))),
            child: Row(children: [
              IconButton(icon: const Icon(Icons.chevron_left, color: kInkFaint), onPressed: () => setState(() => periodStart = DateTime(s.year, s.month - 1, 26))),
              Expanded(child: Text('${df.format(s)} → ${df.format(e)}', textAlign: TextAlign.center, style: const TextStyle(fontFamily: kFontMono, fontSize: 12, color: kInk))),
              IconButton(icon: const Icon(Icons.chevron_right, color: kInkFaint), onPressed: () => setState(() => periodStart = DateTime(s.year, s.month + 1, 26))),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kRuleSoft))),
            child: Row(children: [
              mini('Đổ', '${fmtNum(tl)} L'),
              mini('Chạy', '${fmtNum(tk)} km'),
              mini('Định mức', '${(tk * dinhMuc / 100).toStringAsFixed(0)} L'),
            ]),
          ),
          row(delta >= 0 ? 'Dư so với định mức' : 'Thiếu so với định mức', '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(2)} L', c: delta >= 0 ? const Color(0xFF2F6B4F) : kRedInk, size: 20, w: FontWeight.w600, last: inP.isEmpty),
          for (var i = 0; i < inP.length; i++) () {
            final f = inP[i];
            final good = f.delta >= 0;
            return Container(
              decoration: BoxDecoration(border: i == inP.length - 1 ? null : const Border(bottom: BorderSide(color: kRuleSoft))),
              child: Row(children: [
                SizedBox(width: 44, child: Text(f.date.length >= 10 ? '${f.date.substring(8, 10)}/${f.date.substring(5, 7)}' : f.date, style: const TextStyle(fontFamily: kFontMono, fontSize: 12, color: kInkSoft))),
                Expanded(child: Text('Đổ ${fmtNum(f.liters)} L · chạy ${fmtNum(f.km)} km', style: const TextStyle(fontSize: 13, color: kInk))),
                Text('${good ? '+' : ''}${f.delta.toStringAsFixed(2)} L', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: good ? const Color(0xFF2F6B4F) : kRedInk)),
                IconButton(icon: const Icon(Icons.delete_outline, size: 18, color: kInkFaint), onPressed: () async { await DB.deleteFuel(f.id!); load(); }),
              ]),
            );
          }(),
        ])),
      ]),
    );
  }
}

// ---------------- Bảng giá ----------------
class PricePage extends StatefulWidget {
  const PricePage({super.key});
  @override
  State<PricePage> createState() => _PricePageState();
}

class _PricePageState extends State<PricePage> {
  List<Band> bands = [];
  String vehicle = vehicles[0];
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async { bands = await DB.bands(); setState(() {}); }

  Future<void> edit(Band? b, String route) async {
    final l = TextEditingController(text: b?.label ?? ''), pr = TextEditingController(text: b == null ? '' : '${b.basePrice}');
    final r = await showDialog<String>(context: context, builder: (c) => AlertDialog(
      title: Text('${b == null ? 'Thêm' : 'Sửa'} mức giá – $route'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: l, decoration: const InputDecoration(labelText: 'Khoảng cách (vd: 0-15 KM)')),
        TextField(controller: pr, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Giá gốc (đ)', helperText: route == 'Nội Thành' ? 'Nội Thành tự nhân x$noiThanhMultiplier' : null)),
      ]),
      actions: [
        if (b != null) TextButton(onPressed: () => Navigator.pop(c, 'del'), child: const Text('XOÁ', style: TextStyle(color: kRed))),
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('HUỶ')),
        FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('LƯU')),
      ],
    ));
    if (r == 'del') await DB.deleteBand(b!.id!);
    if (r == 'save' && int.tryParse(pr.text) != null) {
      await DB.saveBand(Band(id: b?.id, vehicle: vehicle, route: route, label: l.text.trim(), basePrice: int.parse(pr.text)));
    }
    load();
  }

  Future<void> importFile() async {
    final res = await FilePicker.pickFiles(type: FileType.any, withData: true);
    if (res == null) return;
    final bytes = res.files.single.bytes ?? await File(res.files.single.path!).readAsBytes();
    final text = utf8.decode(bytes).trim();
    List<Map<String, dynamic>> rows;
    if (text.startsWith('[') || text.startsWith('{')) {
      final j = jsonDecode(text);
      rows = List<Map<String, dynamic>>.from((j is Map ? j['bands'] : j) as List);
    } else {
      final lines = const LineSplitter().convert(text).where((e) => e.trim().isNotEmpty).toList();
      final sep = lines.first.contains(';') ? ';' : ',';
      rows = [
        for (final ln in lines.skip(lines.first.toLowerCase().contains('vehicle') ? 1 : 0))
          if (ln.split(sep).length >= 4) {'vehicle': ln.split(sep)[0], 'route': ln.split(sep)[1], 'label': ln.split(sep)[2], 'base_price': ln.split(sep).sublist(3).join()}
      ];
    }
    if (!mounted) return;
    final replace = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text('Nhập ${rows.length} mức giá'), content: const Text('Thay thế toàn bộ bảng giá cũ hay thêm vào?'), actions: [
      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('THÊM VÀO')),
      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('THAY THẾ')),
    ]));
    if (replace == null) return;
    final n = await DB.importBands(rows, replace: replace);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Đã nhập $n mức giá, đã tính lại các chuyến')));
    load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Bảng giá'), actions: [
          IconButton(tooltip: 'Nhập CSV/JSON', icon: const Icon(Icons.file_upload), onPressed: importFile),
        ]),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          DropdownButtonFormField(value: vehicle, decoration: const InputDecoration(labelText: 'Loại xe'), items: [for (final v in vehicles) DropdownMenuItem(value: v, child: Text(v))], onChanged: (v) => setState(() => vehicle = v!)),
          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Nhập giá gốc. Nội Thành tự nhân x1.28. Sửa giá sẽ tự tính lại tất cả chuyến.\nCSV: vehicle,route,label,base_price', style: TextStyle(fontSize: 12, color: Colors.grey))),
          for (final r in routeTypes) Card(elevation: 0, color: kPaperCard, shape: kCardShape, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ListTile(title: Text(r, style: const TextStyle(fontWeight: FontWeight.bold, color: kRed)), trailing: IconButton(icon: const Icon(Icons.add), onPressed: () => edit(null, r))),
            for (final b in bands.where((b) => b.vehicle == vehicle && b.route == r)) ListTile(
              dense: true, onTap: () => edit(b, r),
              title: Text(b.label + (b.placeholder ? '  (tạm)' : ''), style: TextStyle(color: b.placeholder ? Colors.orange : null)),
              subtitle: r == 'Nội Thành' ? Text('Gốc ${vnd(b.basePrice)} x1.28') : null,
              trailing: Text(vnd(b.price), style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold)),
            ),
          ])),
        ]),
      );
}
