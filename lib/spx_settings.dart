import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'spx_capture.dart';
import 'spx_pending.dart';
import 'db.dart';

const kRed = Color(0xFFE8590C);
const kOrange = Color(0xFFFF7043);

class SpxSettingsPage extends StatefulWidget {
  const SpxSettingsPage({super.key, this.debugEnabled, this.debugPackage, this.debugLabel, this.debugPending});
  final bool? debugEnabled;
  final String? debugPackage, debugLabel;
  final int? debugPending;
  @override
  State<SpxSettingsPage> createState() => _SpxSettingsPageState();
}

class _SpxSettingsPageState extends State<SpxSettingsPage> with WidgetsBindingObserver {
  bool enabled = false;
  String? pkg, label;
  int pending = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    SpxCapture.instance.start();
    SpxCapture.instance.events.listen((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    if (st == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (widget.debugEnabled != null) {
      enabled = widget.debugEnabled!;
      pkg = widget.debugPackage;
      label = widget.debugLabel;
      pending = widget.debugPending ?? 0;
      _loading = false;
      return;
    }
    final e = await SpxCapture.instance.isEnabled();
    final p = await SpxCapture.instance.detectedPackage();
    final l = await SpxCapture.instance.detectedLabel();
    final n = await DB.pendingCount();
    if (!mounted) return;
    setState(() { enabled = e; pkg = p; label = l; pending = n; _loading = false; });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2ECDF),
      appBar: AppBar(title: const Text('Tự lấy chuyến từ SPX'), backgroundColor: kRed, foregroundColor: Colors.white, centerTitle: false),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: [
              Card(elevation: 0, color: kPaperCard, shape: kCardShape, 
                elevation: 0.6,
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(
                        width: 44, height: 44,
                        decoration: BoxDecoration(color: kOrange.withValues(alpha: .15), borderRadius: BorderRadius.circular(10)),
                        child: const Icon(Icons.accessibility_new, color: kRed),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Tự lấy chuyến từ SPX', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text(enabled ? 'Đang bật' : 'Đang tắt', style: TextStyle(fontSize: 13, color: enabled ? Colors.green.shade700 : Colors.black54, fontWeight: FontWeight.w600)),
                      ])),
                    ]),
                    const SizedBox(height: 12),
                    const Text(
                      'Khi bật, Sổ Thu Nhập chỉ đọc chữ trên màn Line Haul của app SPX Tài xế để lấy mã trip, ngày, nơi đi, nơi đến và điểm ghép. Giá do anh em tự chọn rồi mới lưu vào sổ. Dữ liệu ở lại máy, không gửi đi đâu.',
                      style: TextStyle(fontSize: 13, height: 1.4, color: Colors.black87),
                    ),
                    const SizedBox(height: 12),
                    if (pkg != null && pkg!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text('Đã nhận diện: ${label == null || label!.isEmpty ? 'SPX Tài xế' : label} ($pkg)', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Text('Chưa nhận ra app SPX. Bật Trợ năng rồi mở màn Line Haul trong app Tài xế; STN sẽ nhận diện một lần và chỉ đọc app đó (không phụ thuộc phiên bản).', style: TextStyle(fontSize: 12, color: Colors.black54)),
                      ),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => SpxCapture.instance.openAccessibilitySettings(),
                        style: FilledButton.styleFrom(backgroundColor: kRed, padding: const EdgeInsets.symmetric(vertical: 12)),
                        icon: const Icon(Icons.settings_suggest),
                        label: const Text('MỞ CÀI ĐẶT TRỢ NĂNG'),
                      ),
                    ),
                    if (pkg != null && pkg!.isNotEmpty)
                      Center(child: TextButton(onPressed: () async { await SpxCapture.instance.resetDetectedPackage(); _refresh(); }, child: const Text('Quên app đã nhận diện'))),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              Card(elevation: 0, color: kPaperCard, shape: kCardShape, 
                elevation: 0.6,
                color: pending > 0 ? const Color(0xFFFFEBEE) : Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: InkWell(
                  key: const ValueKey('spx-pending-entry'),
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => const PendingTripsPage()));
                    _refresh();
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Row(children: [
                      Icon(Icons.playlist_add_check, color: pending > 0 ? kRed : Colors.black54),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Chuyến chờ ($pending)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: pending > 0 ? kRed : Colors.black87))),
                      if (pending > 0)
                        Container(
                          constraints: const BoxConstraints(minWidth: 22),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: const BoxDecoration(color: kRed, borderRadius: BorderRadius.all(Radius.circular(11))),
                          alignment: Alignment.center,
                          child: Text('$pending', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, color: pending > 0 ? kRed : Colors.black45),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(elevation: 0, color: kPaperCard, shape: kCardShape, 
                elevation: 0.6,
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: const Padding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Máy Android 13 trở lên, cài bằng file APK', style: TextStyle(fontWeight: FontWeight.bold, color: kRed, fontSize: 14)),
                    SizedBox(height: 8),
                    Text(
                      '1. Vào Cài đặt > Ứng dụng > Sổ Thu Nhập\n'
                      '2. Bấm ba chấm góc trên > Cho phép cài đặt hạn chế\n'
                      '3. Quay lại Cài đặt > Trợ năng > bật Sổ Thu Nhập\n'
                      '4. Xác nhận cảnh báo quyền của máy\n\n'
                      'Máy Oppo / ColorOS: nếu không thấy mục Trợ năng, vào Thông tin ứng dụng > biểu tượng ba chấm > Cho phép cài đặt hạn chế.',
                      style: TextStyle(fontSize: 13, height: 1.5, color: Colors.black87),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              Center(child: TextButton(onPressed: () => SpxCapture.instance.openAppInfo(), child: const Text('Mở thông tin ứng dụng'))),
              const SizedBox(height: 8),
              Card(elevation: 0, color: kPaperCard, shape: kCardShape, 
                elevation: 0.6,
                color: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                  child: Column(children: [
                    const ListTile(
                      leading: Icon(Icons.phone_iphone, color: Colors.black54),
                      title: Text('Không dùng được trên iPhone', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: Text('iOS không có quyền Trợ năng kiểu này.', style: TextStyle(fontSize: 12)),
                    ),
                    const ListTile(
                      leading: Icon(Icons.visibility_off_outlined, color: Colors.black54),
                      title: Text('Chỉ đọc app SPX Tài xế', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: Text('Không đọc tin nhắn, ngân hàng hay app khác.', style: TextStyle(fontSize: 12)),
                    ),
                    const ListTile(
                      leading: Icon(Icons.toggle_off, color: Colors.black54),
                      title: Text('Tắt bất cứ lúc nào', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: Text('Tắt trong Cài đặt Trợ năng là dừng đọc ngay.', style: TextStyle(fontSize: 12)),
                    ),
                  ]),
                ),
              ),
            ]),
    );
  }
}
