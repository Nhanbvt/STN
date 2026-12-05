import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'hub_region.dart';

const kHubRed = kRedInk;

/// Thanh 3 tab Nội thành | Nội vùng | Seller (gạch chân tab đang chọn).
class HubRegionBar extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const HubRegionBar({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kRule))),
        child: Row(children: [
          for (var i = 0; i < kRegionOrder.length; i++)
            Expanded(child: _Seg(
              label: kRegionLabels[kRegionOrder[i]]!,
              selected: value == kRegionOrder[i],
              onTap: () => onChanged(kRegionOrder[i]),
            )),
        ]),
      ),
    );
  }
}

class _Seg extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Seg({required this.label, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(border: selected ? const Border(bottom: BorderSide(color: kRedInk, width: 2)) : null),
          child: Text(label,
              style: TextStyle(
                  color: selected ? kRedInk : kInkSoft,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  fontSize: 14)),
        ),
      );
}

String hubRegionOf(Map<String, Object?> h) {
  final r = '${h['region'] ?? ''}'.trim();
  if (r == kRegionNoiThanh || r == kRegionNoiVung || r == kRegionSeller) return r;
  return classifyHubRegion('${h['name'] ?? ''}');
}
