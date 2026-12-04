import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'contact_upload.dart';
import 'db.dart';

/// Repo PRIVATE chứa bản sao lưu.
const _repo = 'https://api.github.com/repos/Nhanbvt/STN-data/contents';

bool _backupBusy = false;

/// Tự sao lưu toàn bộ dữ liệu của máy này (Android và iOS).
/// Dùng token dán trong trang Admin; chỉ tải lên khi dữ liệu thay đổi.
Future<void> autoBackup() async {
  if (_backupBusy) return;
  _backupBusy = true;
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final token = await DB.get('admin_gh_token');
    if (token.isEmpty) return;
    final data = await DB.exportAll();
    final bytes = utf8.encode(jsonEncode(data));
    final hash = sha256.convert(bytes).toString();
    if (hash == await DB.get('admin_backup_hash')) return;

    final id = await deviceId();
    final url = Uri.parse('$_repo/backups/${Platform.operatingSystem}-$id.json');
    Future<(int, String)> call(String method, [Object? body]) async {
      final req = await c.openUrl(method, url);
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('Authorization', 'Bearer $token');
      req.headers.set('User-Agent', 'SoThuNhap');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      return (res.statusCode, await res.transform(utf8.decoder).join());
    }

    final (gs, gb) = await call('GET');
    if (gs != 200 && gs != 404) return;
    final sha = gs == 200 ? (jsonDecode(gb) as Map)['sha'] as String? : null;
    final (ps, _) = await call('PUT', {
      'message': 'backup ${Platform.operatingSystem}',
      'content': base64Encode(bytes),
      if (sha != null) 'sha': sha,
    });
    if (ps == 200 || ps == 201) await DB.set('admin_backup_hash', hash);
  } catch (_) {
    // Mất mạng: lần mở app sau thử lại.
  } finally {
    _backupBusy = false;
    c.close(force: true);
  }
}
