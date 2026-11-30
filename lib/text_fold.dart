/// Bỏ dấu tiếng Việt + viết thường, để tìm kiếm không phân biệt hoa/thường và dấu.
library;

const _src = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
const _dst = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';

final Map<int, int> _map = {
  for (var i = 0; i < _src.length; i++) _src.codeUnitAt(i): _dst.codeUnitAt(i),
};

String foldVi(String s) {
  final lower = s.toLowerCase();
  final out = StringBuffer();
  for (final c in lower.codeUnits) {
    // Bỏ dấu tổ hợp (Unicode NFD: U+0300–U+036F) nếu chuỗi gõ theo kiểu tổ hợp.
    if (c >= 0x0300 && c <= 0x036F) continue;
    out.writeCharCode(_map[c] ?? c);
  }
  return out.toString();
}

/// Chuỗi [haystack] có chứa [query] không (bỏ dấu, không phân biệt hoa/thường, gộp khoảng trắng).
bool foldContains(String haystack, String query) {
  final q = foldVi(query).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (q.isEmpty) return true;
  return foldVi(haystack).replaceAll(RegExp(r'\s+'), ' ').contains(q);
}
