import 'hub_sync.dart';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'contacts.dart';
import 'db.dart';
import 'exchange.dart';
import 'hub_region.dart';
import 'hub_region_bar.dart';
import 'app_theme.dart';

const _red = kRedInk;
const titles = ['Anh', 'Chị'];

Future<void> call(String phone) => launchUrl(Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^\d+]'), '')));

String zaloNum(String phone) {
  var d = phone.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('84')) d = '0${d.substring(2)}';
  if (d.isNotEmpty && !d.startsWith('0')) d = '0$d';
  return d;
}

Future<void> zalo(String phone) => launchUrl(Uri.parse('https://zalo.me/${zaloNum(phone)}'), mode: LaunchMode.externalApplication);

Widget _act(String t, Color c, VoidCallback f) => Padding(padding: const EdgeInsets.only(left: 4), child: OutlinedButton(onPressed: f, style: OutlinedButton.styleFrom(foregroundColor: c, side: BorderSide(color: c), padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 30), tapTargetSize: MaterialTapTargetSize.shrinkWrap, textStyle: const TextStyle(fontSize: 12)), child: Text(t)));

String shareText(Map h) {
  final cs = contactsOf(h);
  return '📞 ${h['name']}\n${cs.isEmpty ? 'Chưa có SĐT' : cs.map((c) => '• ${c.label}').join('\n')}${'${h['note'] ?? ''}'.isEmpty ? '' : '\n${h['note']}'}';
}

class PhonePage extends StatefulWidget {
  const PhonePage({super.key});
  @override
  State<PhonePage> createState() => _PhonePageState();
}

class _PhonePageState extends State<PhonePage> {
  List<Map<String, Object?>> rows = [];
  Map<String, String> hubRegions = {};
  String q = '';
  String region = kRegionNoiThanh;
  @override
  void initState() { super.initState(); load(); syncHubData().then((r) { if (r.changed) load(); if (r.phoneNotice != null && mounted) { pendingHubPhoneNotice = null; ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.phoneNotice!))); } }); }
  Future<void> load() async {
    rows = await DB.phones();
    hubRegions = {for (final h in await DB.hubs()) DB.key(h['name']): hubRegionOf(h)};
    if (mounted) setState(() {});
  }

  String _regionOf(Map<String, Object?> h) => hubRegions[DB.key(h['name'])] ?? classifyHubRegion('${h['name'] ?? ''}');

  Future<void> edit([Map<String, Object?>? h]) async {
    final r = await showDialog<bool>(context: context, builder: (_) => PhoneDialog(item: h, region: h == null ? region : null));
    if (r == true) load();
  }

  Future<void> toggleInactive(Map<String, Object?> h, Contact c) async {
    final cs = contactsOf(h);
    final t = cs.where((x) => x.phone == c.phone && x.name == c.name && x.title == c.title).firstOrNull;
    if (t == null) return;
    t.inactive = !t.inactive;
    await DB.savePhone({...h, 'contacts': cs});
    load();
  }

  @override
  Widget build(BuildContext context) {
    final shown = rows.where((h) {
      if (_regionOf(h) != region) return false;
      return q.isEmpty || '${h['name']} ${contactsOf(h).map((c) => '${c.label} ${c.digits}').join(' ')} ${h['note']}'.toLowerCase().contains(q.toLowerCase());
    }).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Số ĐT Hub'), actions: [
      ]),
      bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 12), child: FilledButton(onPressed: () => edit(), child: const Text('Thêm số ĐT hub', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600))))),
      body: Column(children: [
        HubRegionBar(value: region, onChanged: (v) => setState(() => region = v)),
        Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 6), child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Tìm hub / tên / số ĐT...'))),
        Expanded(child: shown.isEmpty ? const Center(child: Text('Chưa có số ĐT. Bấm + để thêm.')) : ListView(padding: const EdgeInsets.only(bottom: 90), children: [
          for (final h in shown) () {
            final cs = sortActiveFirst(contactsOf(h));
            return Container(margin: const EdgeInsets.symmetric(horizontal: 16), decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kRuleSoft))), child: InkWell(
              onTap: () => edit(h),
              child: Padding(padding: const EdgeInsets.fromLTRB(0, 10, 0, 10), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.only(top: 2, right: 12), child: Icon(cs.isEmpty ? Icons.phone_disabled : Icons.phone, color: cs.isEmpty ? kInkFaint : _red, size: 20)),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${h['name']}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: kInk)),
                  if (cs.isEmpty) const Text('Chưa có SĐT', style: TextStyle(color: Colors.grey)),
                  for (final c in cs) () {
                    final g = c.inactive;
                    final ts = TextStyle(fontSize: 14, color: g ? Colors.grey : Colors.black87, decoration: g ? TextDecoration.lineThrough : null);
                    final who = c.name.isEmpty ? '${c.title} (chưa có tên)' : '${c.title} ${c.name}';
                    return Opacity(opacity: g ? 0.55 : 1, child: Padding(padding: const EdgeInsets.only(top: 4, bottom: 4, right: 4), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                        Text(who, style: ts.copyWith(fontWeight: FontWeight.w600)),
                        InkWell(onTap: () => toggleInactive(h, c), child: Row(mainAxisSize: MainAxisSize.min, children: [
                          SizedBox(width: 26, height: 26, child: Checkbox(value: g, activeColor: _red, visualDensity: VisualDensity.compact, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap, onChanged: (_) => toggleInactive(h, c))),
                          Text(g ? 'Ko dùng nữa' : 'Ko dùng', style: TextStyle(fontSize: 11, color: g ? _red : Colors.black54, fontWeight: FontWeight.bold)),
                        ])),
                      ]),
                      if (c.phone.isNotEmpty) Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 2, runSpacing: 2, children: [
                        Text(c.phone, style: ts.copyWith(color: g ? kInkFaint : kInk, fontWeight: FontWeight.w600, fontFamily: 'monospace')),
                        if (c.digits.isNotEmpty) ...[_act('📞 Gọi', g ? kInkFaint : const Color(0xFF2F6B4F), () => call(c.phone)), _act('💬 Nhắn tin', g ? kInkFaint : kInk, () => zalo(c.phone))],
                      ]),
                    ])));
                  }(),
                  if ('${h['note'] ?? ''}'.isNotEmpty) Text('${h['note']}', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                ])),
                PopupMenuButton<String>(onSelected: (v) async {
                  if (v == 'share') await Share.share(shareText(h), subject: '${h['name']}');
                  if (v == 'edit') edit(h);
                }, itemBuilder: (_) => const [PopupMenuItem(value: 'share', child: Text('📤 Chia sẻ (Zalo...)')), PopupMenuItem(value: 'edit', child: Text('➕ Thêm SĐT / đánh dấu'))]),
              ])),
            ));
          }(),
        ])),
      ]),
    );
  }
}

class PhoneDialog extends StatefulWidget {
  final Map<String, Object?>? item;
  final String? region;
  const PhoneDialog({super.key, this.item, this.region});
  @override
  State<PhoneDialog> createState() => _PhoneDialogState();
}

class _Row { String title; bool inactive; final bool saved; final Contact? orig; final TextEditingController name, phone; _Row(Contact c, {this.saved = false}) : orig = saved ? c : null, title = titles.contains(c.title) ? c.title : 'Anh', inactive = c.inactive, name = TextEditingController(text: c.name), phone = TextEditingController(text: c.phone); }

class _PhoneDialogState extends State<PhoneDialog> {
  late final name = TextEditingController(text: '${widget.item?['name'] ?? ''}');
  late final note = TextEditingController(text: '${widget.item?['note'] ?? ''}');
  late final List<_Row> cs = [for (final c in contactsOf(widget.item ?? {})) _Row(c, saved: true)];
  List<String> names = [];
  @override
  void initState() {
    super.initState();
    if (cs.isEmpty) cs.add(_Row(Contact()));
    () async { final h = (await DB.hubs()).map((e) => '${e['name']}'); final p = await DB.places(); names = {...p, ...h}.toList(); if (mounted) setState(() {}); }();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.item == null ? 'Thêm số ĐT Hub' : 'Sửa số ĐT Hub'),
        content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Autocomplete<String>(
            initialValue: name.value,
            optionsBuilder: (v) => names.where((p) => v.text.isEmpty || p.toLowerCase().contains(v.text.toLowerCase())),
            onSelected: (v) => name.text = v,
            fieldViewBuilder: (c, ctl, fn, _) { ctl.addListener(() => name.text = ctl.text); return TextField(controller: ctl, focusNode: fn, readOnly: widget.item != null, decoration: const InputDecoration(labelText: 'Tên hub')); },
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < cs.length; i++) if (cs[i].saved) Card(elevation: 0, color: kPaperCard, shape: kCardShape, color: Colors.grey.shade100, margin: const EdgeInsets.symmetric(vertical: 4), child: CheckboxListTile(dense: true, controlAffinity: ListTileControlAffinity.trailing, value: cs[i].inactive, onChanged: (v) => setState(() => cs[i].inactive = v!),
            title: Text(cs[i].orig!.label, style: TextStyle(decoration: cs[i].inactive ? TextDecoration.lineThrough : null, color: cs[i].inactive ? Colors.grey : null)), subtitle: const Text('Không dùng nữa (số đã lưu không sửa/xoá được)', style: TextStyle(fontSize: 11)))) else Card(elevation: 0, color: kPaperCard, shape: kCardShape, color: Colors.grey.shade50, margin: const EdgeInsets.symmetric(vertical: 4), child: Padding(padding: const EdgeInsets.fromLTRB(8, 0, 0, 8), child: Column(children: [
            Row(children: [
              DropdownButton<String>(value: cs[i].title, underline: const SizedBox(), items: [for (final t in titles) DropdownMenuItem(value: t, child: Text(t))], onChanged: (v) => setState(() => cs[i].title = v!)),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: cs[i].name, decoration: const InputDecoration(labelText: 'Tên', isDense: true))),
              IconButton(tooltip: 'Xoá liên hệ', icon: const Icon(Icons.remove_circle_outline, color: _red), onPressed: () => setState(() { cs.removeAt(i); if (cs.isEmpty) cs.add(_Row(Contact())); })),
            ]),
            Padding(padding: const EdgeInsets.only(right: 8), child: TextField(controller: cs[i].phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Số điện thoại', isDense: true, prefixIcon: Icon(Icons.phone, size: 18)))),
          ]))),
          TextButton.icon(onPressed: () => setState(() => cs.add(_Row(Contact()))), icon: const Icon(Icons.person_add), label: const Text('Thêm số điện thoại')),
          TextField(controller: note, decoration: const InputDecoration(labelText: 'Ghi chú (ca trực, cổng...)')),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('HUỶ')),
          FilledButton(onPressed: () async {
            if (name.text.trim().isEmpty) return;
            final list = [for (final r in cs) r.saved ? (r.orig!.copy()..inactive = r.inactive) : Contact(title: r.title, name: r.name.text.trim(), phone: r.phone.text.trim())].where((c) => c.phone.isNotEmpty || c.name.isNotEmpty).toList();
            final n = name.text.trim();
            await DB.savePhone({'id': widget.item?['id'], 'name': n, 'contacts': list, 'note': note.text.trim()});
            // Hub mới thêm từ ô đang chọn → gắn region (không đè region hub đã có).
            if (widget.item == null && widget.region != null) {
              final exist = (await DB.hubs()).where((h) => DB.key(h['name']) == DB.key(n)).toList();
              if (exist.isEmpty) {
                await DB.saveHub({'name': n, 'lat': null, 'lng': null, 'note': '', 'region': widget.region});
              } else if ('${exist.first['region'] ?? ''}'.trim().isEmpty) {
                await DB.saveHub({...exist.first, 'region': widget.region});
              }
            }
            if (context.mounted) Navigator.pop(context, true);
          }, child: const Text('LƯU')),
        ],
      );
}

String _cell(Object? v) { final s = '${v ?? ''}'; return s.contains(RegExp('[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s; }

Future<void> exportPhones(BuildContext context, List<Map<String, Object?>> rows) async {
  final csv = await showDialog<bool>(context: context, builder: (c) => SimpleDialog(title: Text('Xuất Số ĐT Hub (${rows.length})'), children: [
    SimpleDialogOption(onPressed: () => Navigator.pop(c, false), child: const Text('📄 File JSON (nhập lại vào app)')),
    SimpleDialogOption(onPressed: () => Navigator.pop(c, true), child: const Text('📊 File CSV (mở bằng Excel / Google Sheets)')),
  ]));
  if (csv == null) return;
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/so_thu_nhap_phones_${DateTime.now().toIso8601String().substring(0, 10)}.${csv ? 'csv' : 'json'}');
  if (csv) {
    final b = StringBuffer('\uFEFFname,title,contact_name,phone,status,note\n');
    for (final r in rows) {
      final cs = contactsOf(r);
      for (final c in cs.isEmpty ? [Contact(title: '')] : cs) { b.writeln([r['name'], c.title, c.name, c.phone, c.phone.isEmpty ? '' : (c.inactive ? 'inactive' : 'active'), r['note']].map(_cell).join(',')); }
    }
    await f.writeAsString(b.toString());
  } else {
    await f.writeAsString(const JsonEncoder.withIndent(' ').convert({'app': 'so_thu_nhap', 'kind': 'phones', 'version': 2, 'items': [
      for (final r in rows) {'name': r['name'], 'phone': contactsOf(r).map((c) => c.phone).join(', '), 'note': r['note'] ?? '', 'contacts': contactsOf(r).map((c) => c.toJson()).toList()},
    ]}));
  }
  await Share.shareXFiles([XFile(f.path)], text: 'Số ĐT Hub - Sổ Thu Nhập');
}

/// Đọc file (JSON mới/cũ hoặc CSV mới/cũ) → {tên hub: (tên gốc, liên hệ, ghi chú)} gộp theo tên.
Map<String, (String, List<Contact>, String)> parsePhoneFile(String text) {
  final t = text.replaceFirst('\uFEFF', '').trim();
  List<Map> raw;
  if (t.startsWith('{') || t.startsWith('[')) {
    final j = jsonDecode(t);
    raw = (j is List ? j : (j['items'] ?? j['phones'] ?? []) as List).cast<Map>();
  } else {
    final rows = parseCsv(t);
    if (rows.isEmpty) return {};
    const alias = {'tên': 'name', 'ten': 'name', 'tên hub': 'name', 'sđt': 'phone', 'sdt': 'phone', 'số điện thoại': 'phone', 'ghi chú': 'note', 'danh xưng': 'title', 'tên liên hệ': 'contact_name', 'trạng thái': 'status', 'trang thai': 'status'};
    final head = rows.first.map((e) => e.trim().toLowerCase()).map((h) => alias[h] ?? h).toList();
    final hasHead = head.contains('name');
    final cols = hasHead ? head : ['name', 'phone', 'note'];
    raw = [for (final r in rows.skip(hasHead ? 1 : 0)) {for (var i = 0; i < cols.length && i < r.length; i++) cols[i]: r[i]}];
  }
  final out = <String, (String, List<Contact>, String)>{};
  for (final m in raw) {
    final (n, cs, note) = contactsFromItem(m);
    if (n.isEmpty) continue;
    final k = DB.key(n);
    final prev = out[k];
    out[k] = prev == null ? (n, cs, note) : (prev.$1, mergeContacts(prev.$2, cs), prev.$3.isEmpty ? note : prev.$3);
  }
  return out;
}

Future<bool> importPhones(BuildContext context) async {
  final m = ScaffoldMessenger.of(context);
  final r = await FilePicker.pickFiles(type: FileType.any, withData: true);
  final bytes = r?.files.single.bytes;
  if (bytes == null) return false;
  Map<String, (String, List<Contact>, String)> inc;
  try { inc = parsePhoneFile(utf8.decode(bytes, allowMalformed: true)); } catch (e) { m.showSnackBar(SnackBar(content: Text('File không đúng định dạng: $e'))); return false; }
  if (inc.isEmpty) { m.showSnackBar(const SnackBar(content: Text('File không có dữ liệu'))); return false; }
  final mine = {for (final x in await DB.phones()) DB.key(x['name']): x};
  final add = <(String, List<Contact>, String)>[];
  final chg = <(Map<String, Object?>, List<Contact>, List<Contact>, String)>[];
  for (final e in inc.entries) {
    final old = mine[e.key];
    if (old == null) { add.add(e.value); continue; }
    final cur = contactsOf(old), merged = mergeContacts(cur, e.value.$2);
    final note = '${old['note'] ?? ''}'.isEmpty ? e.value.$3 : '${old['note']}';
    if (!sameContacts(cur, merged) || note != '${old['note'] ?? ''}') chg.add((old, cur, merged, note));
  }
  if (add.isEmpty && chg.isEmpty) { m.showSnackBar(SnackBar(content: Text('Đã đối chiếu ${inc.length} hub: không có gì mới'))); return false; }
  if (!context.mounted) return false;
  final pick = {for (var i = 0; i < chg.length; i++) i};
  String fmt(List<Contact> cs) => cs.isEmpty ? '(trống)' : cs.map((c) => c.inactive ? '${c.label} ⛔ không dùng nữa' : c.label).join('\n');
  final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, ss) => AlertDialog(
    title: const Text('Đối chiếu Số ĐT Hub'),
    content: SizedBox(width: 420, child: ListView(shrinkWrap: true, children: [
      Text('File có ${inc.length} hub.\n➕ Hub mới: ${add.length}\n✏️ Có SĐT mới / khác: ${chg.length}', style: const TextStyle(fontWeight: FontWeight.bold)),
      if (add.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Mới: ${add.take(15).map((e) => e.$1).join(', ')}${add.length > 15 ? '…' : ''}', style: const TextStyle(fontSize: 12))),
      if (chg.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Chọn hub muốn cập nhật theo file (SĐT cũ vẫn giữ, số "không dùng nữa" chỉ bị đánh dấu, không xoá):')),
      for (var i = 0; i < chg.length; i++) CheckboxListTile(dense: true, value: pick.contains(i), onChanged: (v) => ss(() => v! ? pick.add(i) : pick.remove(i)),
        title: Text('${chg[i].$1['name']}'), subtitle: Text('Đang có:\n${fmt(chg[i].$2)}\nSau khi cập nhật:\n${fmt(chg[i].$3)}')),
    ])),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('HUỶ')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('CẬP NHẬT'))],
  )));
  if (ok != true) return false;
  for (final a in add) { await DB.savePhone({'id': null, 'name': a.$1, 'contacts': a.$2, 'note': a.$3}); }
  for (final i in pick) { final (old, _, merged, note) = chg[i]; await DB.savePhone({...old, 'contacts': merged, 'note': note}); }
  m.showSnackBar(SnackBar(content: Text('Đã thêm ${add.length} hub, cập nhật ${pick.length} hub')));
  return true;
}
