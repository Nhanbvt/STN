
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'check_tien_lock.dart';

class SecureCheckTienStore implements CheckTienStore {
  final FlutterSecureStorage s;
  SecureCheckTienStore({FlutterSecureStorage? s}) : s = s ?? const FlutterSecureStorage();
  @override
  Future<String?> read(String key) => s.read(key: key);
  @override
  Future<void> write(String key, String value) => s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => s.delete(key: key);
}

class PrefsCheckTienStore implements CheckTienStore {
  final SharedPreferences p;
  PrefsCheckTienStore(this.p);
  @override
  Future<String?> read(String key) async => p.getString(key);
  @override
  Future<void> write(String key, String value) async { await p.setString(key, value); }
  @override
  Future<void> delete(String key) async { await p.remove(key); }
}

CheckTienLock? _cached;
Future<CheckTienLock> defaultCheckTienLock() async {
  if (_cached != null) return _cached!;
  final prefs = await SharedPreferences.getInstance();
  _cached = CheckTienLock(secure: SecureCheckTienStore(), boot: PrefsCheckTienStore(prefs));
  return _cached!;
}

/// Cho test: xoá singleton.
void resetDefaultCheckTienLock() => _cached = null;
