import 'dart:convert';
import 'dart:io';
import 'db.dart';
import 'spx_parser.dart';

/// File dùng chung giữa các máy, nằm trong repo PRIVATE.
const _url = 'https://api.github.com/repos/Nhanbvt/STN-data/contents/sync/data.json';

/// Chuyến có mã SPX: nhận dạng theo mã. Không mã: theo tripKey của app.
String _key(Map t) {
  final code = tripCodeOf('${t['note'] ?? ''}');
  return code == null ? DB.tripKey(t) : 'M:${code.toUpperCase()}';
}

bool _syncing = false;

/// Gộp hai chiều chuyến và xăng. Chỉ THÊM, không xoá hay sửa dữ liệu trên máy.
Future<String> syncTrips() async {
  if (_syncing) return 'Đang đồng bộ...';
  _syncing = true;
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final token = await DB.get('admin_gh_token');
    if (token.isEmpty) return 'Chưa có token. Vào Admin để dán token';

    Future<(int, String)> call(String method, {String accept = 'application/vnd.github+json', Object? body}) async {
      final req = await c.openUrl(method, Uri.parse(_url));
      req.headers.set('Accept', accept);
      req.headers.set('Authorization', 'Bearer $token');
      req.headers.set('User-Agent', 'SoThuNhap');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      return (res.statusCode, await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 60)));
    }

    // 1. Tải file chung
    final (ms, mb) = await call('GET');
    if (ms != 200 && ms != 404) return 'Lỗi đọc dữ liệu ($ms)';
    String? sha;
    Map<String, dynamic> remote = {};
    if (ms == 200) {
      sha = (jsonDecode(mb) as Map)['sha'] as String?;
      final (rs, rb) = await call('GET', accept: 'application/vnd.github.raw+json');
      if (rs != 200) return 'Lỗi tải dữ liệu ($rs)';
      remote = jsonDecode(rb) as Map<String, dynamic>;
    }

    // 2. Thêm vào máy những gì máy chưa có
    var addedTrips = 0, addedFuel = 0;
    final bandRows = await DB.db.query('bands');
    String bandName(Map b) => '${b['vehicle']}|${b['route']}|${b['label']}';
    final bandIds = {for (final b in bandRows) bandName(b): b['id'] as int};
    await DB.db.transaction((tx) async {
      final seen = {for (final t in await tx.query('trips')) _key(t)};
      for (final r in (remote['trips'] as List? ?? [])) {
        final row = Map<String, Object?>.from(r as Map);
        final band = row.remove('band') as String?;
        row.remove('id');
        row['band_id'] = bandIds[band];
        if (!seen.add(_key(row))) continue;
        await tx.insert('trips', row);
        addedTrips++;
      }
      final seenFuel = {for (final f in await tx.query('fuel')) DB.fuelKey(f)};
      for (final r in (remote['fuel'] as List? ?? [])) {
        final row = Map<String, Object?>.from(r as Map)..remove('id');
        if (!seenFuel.add(DB.fuelKey(row))) continue;
        await tx.insert('fuel', row);
        addedFuel++;
      }
    });
    await DB.seedNotifiedFromExisting(DB.db);

    // 3. Đẩy bản đã gộp lên lại
    final names = {for (final b in await DB.db.query('bands')) b['id']: bandName(b)};
    final data = {
      'trips': [
        for (final t in await DB.db.query('trips', orderBy: 'date, id'))
          {...t, 'band': names[t['band_id']]}..remove('id')..remove('band_id')
      ],
      'fuel': [
        for (final f in await DB.db.query('fuel', orderBy: 'date, id'))
          {...f}..remove('id')
      ],
    };
    final (ps, _) = await call('PUT', body: {
      'message': 'sync ${Platform.operatingSystem}',
      'content': base64Encode(utf8.encode(jsonEncode(data))),
      if (sha != null) 'sha': sha,
    });
    if (ps == 409) return 'Máy kia vừa đồng bộ, hãy bấm lại';
    if (ps != 200 && ps != 201) return 'Đã nhận $addedTrips chuyến, nhưng lỗi tải lên ($ps)';
    return 'Đồng bộ xong: thêm $addedTrips chuyến, $addedFuel lần đổ xăng';
  } catch (e) {
    return 'Lỗi đồng bộ: kiểm tra mạng và thử lại';
  } finally {
    _syncing = false;
    c.close(force: true);
  }
}
