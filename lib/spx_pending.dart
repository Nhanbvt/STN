import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'db.dart';
import 'spx_parser.dart';

const kRed = Color(0xFFD32F2F);
const kOrange = Color(0xFFFF7043);
final _money = NumberFormat('#,###', 'vi_VN');
String _vnd(num v) => '${_money.format(v.round())} đ';
String _ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

class PendingTripsPage extends StatefulWidget {
  const PendingTripsPage({super.key, this.vehicle, this.initialItems, this.initialBands});
  final String? vehicle;
  final List<PendingTrip>? initialItems;
  final List<Band>? initialBands;
  @override
  State<PendingTripsPage> createState() => _PendingTripsPageState();
}

class _PendingTripsPageState extends State<PendingTripsPage> {
  List<PendingTrip> items = [];
  List<Band> bands = [];
  String vehicle = vehicles[0];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.initialItems != null) {
      vehicle = widget.vehicle ?? vehicles[0];
      bands = widget.initialBands ?? [];
      items = widget.initialItems!;
      _loading = false;
      return;
    }
    final v = widget.vehicle ?? await DB.get('vehicle', vehicles[0]);
    final b = await DB.bands();
    final p = await DB.pendingTrips();
    if (!mounted) return;
    setState(() { vehicle = v; bands = b; items = p; _loading = false; });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: AppBar(title: const Text('Chuyến chờ xác nhận'), backgroundColor: kRed, foregroundColor: Colors.white, centerTitle: false),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? const Center(child: Text('Không có chuyến chờ xác nhận'))
              : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: const Color(0xFFFFEBEE), borderRadius: BorderRadius.circular(12)),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Icon(Icons.info_outline, color: kRed, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(
                        'Đã lấy ${items.length} chuyến từ SPX Tài xế. Chọn loại hành trình và giá, rồi bấm Lưu. Mã đã có trong sổ thì đã bỏ qua.',
                        style: const TextStyle(fontSize: 13, height: 1.35, color: Colors.black87),
                      )),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  for (final t in items) ...[
                    _PendingCard(
                      key: ValueKey(t.id ?? t.code),
                      trip: t,
                      vehicle: vehicle,
                      bands: bands,
                      onChanged: _load,
                    ),
                    const SizedBox(height: 10),
                  ],
                ]),
    );
  }
}

class _PendingCard extends StatefulWidget {
  const _PendingCard({super.key, required this.trip, required this.vehicle, required this.bands, required this.onChanged});
  final PendingTrip trip;
  final String vehicle;
  final List<Band> bands;
  final VoidCallback onChanged;
  @override
  State<_PendingCard> createState() => _PendingCardState();
}

class _PendingCardState extends State<_PendingCard> {
  late String date, route;
  int? bandId;
  late List<SpxStop> stops;

  @override
  void initState() {
    super.initState();
    date = widget.trip.date;
    route = '';
    stops = [for (final s in widget.trip.effectiveStops) s];
  }

  List<Band> get options => widget.bands.where((b) => b.vehicle == widget.vehicle && b.route == route).toList();

  String get dateLabel {
    final p = date.split('-');
    return p.length >= 3 ? '${p[2]}/${p[1]}' : date;
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: DateTime.tryParse(date) ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (d != null) setState(() => date = _ymd(d));
  }

  Future<void> _save() async {
    if (route.isEmpty || bandId == null) return;
    if (widget.trip.isIncomplete) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Còn thiếu ${widget.trip.missingCount} điểm, mở chi tiết chuyến trong SPX để lấy đủ')));
      return;
    }
    if (stops.isEmpty || stops.first.name.trim().isEmpty || stops.last.name.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Thiếu nơi lấy hoặc nơi đến')));
      return;
    }
    if (await DB.codeExists(widget.trip.code)) {
      if (!mounted) return;
      await showDialog(context: context, builder: (c) => AlertDialog(
        title: const Text('Trùng mã trip'),
        content: Text('Mã trip "${widget.trip.code}" đã có trong sổ. Chuyến này sẽ không được lưu thêm.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ));
      return;
    }
    final t = widget.trip.copyWith(date: date, stops: stops);
    await DB.saveTrip(Trip(
      date: date,
      route: route,
      vehicle: widget.vehicle,
      from: t.fromPoints,
      to: t.toPoints,
      bandId: bandId,
      note: formatSpxNote(t.code, stops, stations: t.stations),
    ));
    if (widget.trip.id != null) await DB.markPendingSaved(widget.trip.id!);
    widget.onChanged();
  }

  Future<void> _skip() async {
    if (widget.trip.id != null) await DB.skipPending(widget.trip.id!);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    if (route.isNotEmpty && !options.any((b) => b.id == bandId)) {
      bandId = null;
    }
    final ready = route.isNotEmpty && bandId != null && !widget.trip.isIncomplete;
    final ghep = widget.trip.ghepCount;
    final band = options.where((b) => b.id == bandId).firstOrNull;
    return Card(
      elevation: 0.6,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            InkWell(
              onTap: _pickDate,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: kOrange.withValues(alpha: .15), borderRadius: BorderRadius.circular(10)),
                child: Text(dateLabel, style: const TextStyle(color: kRed, fontWeight: FontWeight.bold, fontSize: 13)),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(child: Text(widget.trip.code, style: TextStyle(fontSize: 13, color: Colors.grey.shade700, fontWeight: FontWeight.w600))),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 4, children: [
            if (ghep > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xFFFFEBEE), borderRadius: BorderRadius.circular(10)),
                child: Text('Ghép $ghep điểm', style: const TextStyle(fontSize: 11, color: kRed, fontWeight: FontWeight.w600)),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: BorderRadius.circular(10)),
              child: Text(widget.trip.stations.isEmpty ? '${stops.length} Trạm' : widget.trip.stations, style: const TextStyle(fontSize: 11, color: Colors.black54)),
            ),
          ]),
          const SizedBox(height: 8),
          Text(
            stops.map((s) => s.name).where((n) => n.trim().isNotEmpty).join(' → '),
            softWrap: true,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.black87, height: 1.3),
          ),
          const SizedBox(height: 4),
          Text(
            stops.map((s) => s.time.isEmpty ? '—' : s.time).join('  ·  '),
            softWrap: true,
            style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
          ),
          if (widget.trip.isIncomplete) ...[
            const SizedBox(height: 8),
            Text(
              'Còn thiếu ${widget.trip.missingCount} điểm, mở chi tiết chuyến trong SPX để lấy đủ',
              softWrap: true,
              style: const TextStyle(fontSize: 13, color: kRed, height: 1.35, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 10),
          const Text('Loại hành trình', style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [
            for (final r in routeTypes)
              ChoiceChip(
                label: Text(r, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: route == r ? Colors.white : Colors.black87)),
                selected: route == r,
                selectedColor: kRed,
                backgroundColor: Colors.grey.shade100,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                side: BorderSide(color: route == r ? kRed : Colors.grey.shade300),
                onSelected: (_) => setState(() { route = r; bandId = null; }),
              ),
          ]),
          const SizedBox(height: 10),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Khoảng cách / giá', isDense: true, border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                isExpanded: true,
                value: options.any((b) => b.id == bandId) ? bandId : null,
                hint: const Text('Chọn mức giá', style: TextStyle(fontSize: 14, color: Colors.grey)),
                items: [for (final b in options) DropdownMenuItem(value: b.id, child: Text('${b.label}: ${_vnd(b.price)}'))],
                onChanged: route.isEmpty ? null : (v) => setState(() => bandId = v),
              ),
            ),
          ),
          if (band != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Giá tính toán: ${_vnd(band.price)}', style: const TextStyle(fontSize: 16, color: Colors.blue, fontWeight: FontWeight.bold))),
          const SizedBox(height: 4),
          Row(children: [
            TextButton(onPressed: _skip, child: const Text('BỎ QUA', style: TextStyle(color: Colors.black54))),
            const Spacer(),
            FilledButton(
              onPressed: ready ? _save : null,
              style: FilledButton.styleFrom(backgroundColor: ready ? kRed : Colors.grey.shade300, foregroundColor: Colors.white, disabledForegroundColor: Colors.white70),
              child: const Text('LƯU'),
            ),
          ]),
        ]),
      ),
    );
  }
}
