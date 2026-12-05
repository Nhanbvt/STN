import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'db.dart';
import 'holidays.dart';

const _kRed = Color(0xFFB8470A);
const kHolidayColor = Color(0xFF8E24AA);
String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
      const SizedBox(width: 4),
      Flexible(child: Text(t, style: const TextStyle(fontSize: 12))),
    ]);

// ---------------- Lịch vận hành ----------------
/// Ô tím = ngày lễ (nghỉ = 1 công khi đã tới ngày; đi làm = công ngày đó x3).
/// Nhấn giữ 1 ngày rồi xác nhận để bật/tắt ngày lễ (lưu trong máy).
class CalendarPage extends StatefulWidget {
  final List<Trip> trips;
  final DateTime month;
  final Map<String, String> hubRegion;
  /// Chỉ dùng cho test: ghi đè ngày lễ ban đầu & không đọc/ghi DB.
  final Map<String, bool>? testOverrides;
  /// Chỉ dùng cho test: giả lập "hôm nay" khi tính công ngày lễ.
  final DateTime? today;
  const CalendarPage({super.key, required this.trips, required this.month, this.hubRegion = const {}, this.testOverrides, this.today});
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime m = widget.month;
  Map<String, bool> ov = {};

  @override
  void initState() {
    super.initState();
    if (widget.testOverrides != null) {
      ov = Map.of(widget.testOverrides!);
    } else {
      DB.holidayOverrides().then((v) { if (mounted) setState(() => ov = v); });
    }
  }

  bool _nv(Trip t) => tripIsNoiVung(t, widget.hubRegion);
  DateTime get _today => widget.today ?? DateTime.now();

  Future<void> confirmToggle(String date) async {
    final on = isHoliday(date, ov);
    final d = date.substring(5).split('-').reversed.join('/');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(on ? 'Bỏ ngày lễ?' : 'Đặt là ngày lễ?'),
        content: Text(on
            ? 'Bỏ ngày lễ $d? Ngày này sẽ tính công như ngày thường.'
            : 'Đặt $d là ngày lễ? Nghỉ = 1 công (khi đã tới ngày), đi làm = công x3.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('HUỶ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(on ? 'BỎ NGÀY LỄ' : 'ĐẶT LÀ NGÀY LỄ')),
        ],
      ),
    );
    if (ok == true) await toggle(date);
  }

  Future<void> toggle(String date) async {
    final before = ov[date];
    final v = toggledOverride(date, ov);
    setState(() { if (v == null) { ov.remove(date); } else { ov[date] = v; } });
    if (widget.testOverrides == null) await DB.setHolidayOverride(date, v);
    if (!mounted) return;
    final d = date.substring(5).split('-').reversed.join('/');
    final on = isHoliday(date, ov);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(on ? 'Đã đặt $d là ngày lễ (nghỉ = 1 công, đi làm = công x3)' : 'Đã bỏ ngày lễ $d'),
        action: SnackBarAction(label: 'HOÀN TÁC', onPressed: () async {
          setState(() { if (before == null) { ov.remove(date); } else { ov[date] = before; } });
          if (widget.testOverrides == null) await DB.setHolidayOverride(date, before);
        }),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final byDay = <String, List<Trip>>{};
    for (final t in widget.trips) { (byDay[normDate(t.date)] ??= []).add(t); }
    final first = DateTime(m.year, m.month, 1), days = DateTime(m.year, m.month + 1, 0).day, lead = first.weekday - 1;
    final hol = holidaysInMonth(m, ov);
    final std = congChuanThang(m);
    final mk = '${m.year}-${m.month.toString().padLeft(2, '0')}';
    final today = _today;
    final todayKey = _ymd(today);
    final p = Payroll.of(widget.trips.where((t) => normDate(t.date).startsWith(mk)).toList(), month: m, holidays: hol, isNoiVung: _nv, today: today);
    return Scaffold(
      appBar: AppBar(title: const Text('Lịch vận hành')),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            IconButton(onPressed: () => setState(() => m = DateTime(m.year, m.month - 1)), icon: const Icon(Icons.chevron_left, color: kInkFaint)),
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text('Tháng ${m.month} ', style: const TextStyle(fontFamily: kFontSerif, fontSize: 26, fontWeight: FontWeight.w500, color: kInk)),
              Text('${m.year}', style: const TextStyle(fontFamily: kFontMono, fontSize: 13, color: kInkFaint)),
            ]),
            IconButton(onPressed: () => setState(() => m = DateTime(m.year, m.month + 1)), icon: const Icon(Icons.chevron_right, color: kInkFaint)),
          ]),
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: kInk))),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text.rich(TextSpan(style: const TextStyle(fontSize: 12, color: kInkSoft), children: [const TextSpan(text: 'Công chuẩn '), TextSpan(text: '$std', style: const TextStyle(fontWeight: FontWeight.w700))])),
              Text.rich(TextSpan(style: const TextStyle(fontSize: 12, color: kInkSoft), children: [const TextSpan(text: 'Ngày lễ '), TextSpan(text: '${p.ngayLe}', style: const TextStyle(fontWeight: FontWeight.w700))])),
              Text.rich(TextSpan(style: const TextStyle(fontSize: 12, color: kInkSoft), children: [const TextSpan(text: 'Đã có '), TextSpan(text: _fmt(p.cong), style: const TextStyle(fontWeight: FontWeight.w700)), const TextSpan(text: ' công')])),
            ]),
          ),
        ])),
        const SizedBox(height: 10),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
          for (final d in ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']) Expanded(child: Center(child: Text(d, style: TextStyle(fontFamily: kFontMono, fontSize: 11, color: d == 'CN' ? kRedInk : kInkFaint)))),
        ])),
        const SizedBox(height: 6),
        Expanded(child: GridView.count(crossAxisCount: 7, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0), mainAxisSpacing: 0, children: [
          for (var i = 0; i < lead; i++) const SizedBox(),
          for (var d = 1; d <= days; d++) () {
            final key = _ymd(DateTime(m.year, m.month, d));
            final ts = byDay[key] ?? const <Trip>[];
            final h = hol.contains(key);
            final future = h && key.compareTo(todayKey) > 0;
            final c = Payroll.congOfDay(ts, holiday: h, isNoiVung: _nv);
            final n = ts.length;
            final color = h ? kRedInk : c >= 1 ? kInk : n > 0 ? const Color(0xFF6B7782) : kPaperCard;
            final light = h || n > 0;
            return GestureDetector(
              key: ValueKey('cal-$key'),
              onLongPress: () => confirmToggle(key),
              child: Container(
                alignment: Alignment.center,
                margin: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4), border: h && n > 0 ? Border.all(color: kInk, width: 2) : (!h && n == 0 ? Border.all(color: kRuleSoft) : null)),
                padding: const EdgeInsets.all(2),
                child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('$d', style: TextStyle(fontFamily: kFontSerif, fontSize: 17, fontWeight: FontWeight.w500, color: light ? kCream : kInkSoft)),
                  // Ô lễ tương lai chỉ hiện "Lễ", không hiện số công (chưa cộng vào "Đã có").
                  if (h) Text((n > 0 && !future) ? 'Lễ ${_fmt(c)}c' : 'Lễ', style: const TextStyle(fontSize: 10, color: kCream, fontWeight: FontWeight.w600))
                  else if (n > 0) Text('$n cuốc', style: const TextStyle(fontSize: 10, color: kCream)),
                ])),
              ),
            );
          }(),
        ])),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 4, children: [
            _legend(const Color(0xFF6B7782), '1 cuốc Nội thành = 0.5 công'),
            _legend(kInk, '≥2 cuốc hoặc Nội vùng = 1 công'),
            _legend(kRedInk, 'Ngày lễ: nghỉ = 1 công (khi đã tới ngày), đi làm = công x3 (1 cuốc 1.5, ≥2 cuốc 3)'),
            const Text('Nhấn giữ một ngày để đặt hoặc bỏ ngày lễ', style: TextStyle(fontSize: 12, color: kInkFaint, fontStyle: FontStyle.italic)),
          ]),
        ),
      ]),
    );
  }
}
