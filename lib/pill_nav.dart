import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Thanh điều hướng dưới màn hình chính: viên thuốc nổi, chỉ có icon.
/// Sổ · Thống kê · [+] · Check tiền · Lịch
class PillNav extends StatelessWidget {
  const PillNav({super.key, required this.onHome, required this.onStats, required this.onAdd, required this.onCheck, required this.onCalendar});
  final VoidCallback onHome, onStats, onAdd, onCheck, onCalendar;

  Widget _btn(String label, IconData icon, VoidCallback onTap, {bool active = false, bool outlined = false}) {
    return Semantics(
      button: true,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 28,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? kRedInk : Colors.transparent,
            border: outlined ? Border.all(color: kRedInk) : null,
          ),
          child: Icon(icon, size: 24, color: active ? kCream : (outlined ? kRedInk : kInkSoft)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: kPaperCard,
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: kRule),
            boxShadow: const [BoxShadow(color: Color(0xFFD9CFBB), offset: Offset(0, 3))],
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            _btn('Sổ', Icons.home_outlined, onHome, active: true),
            _btn('Thống kê', Icons.bar_chart, onStats),
            _btn('Thêm chuyến', Icons.add, onAdd, outlined: true),
            _btn('Check tiền', Icons.check_circle_outline, onCheck),
            _btn('Lịch', Icons.calendar_month_outlined, onCalendar),
          ]),
        ),
      ),
    );
  }
}
