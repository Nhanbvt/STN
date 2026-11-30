
import 'dart:math';
import 'activation_core.dart';

const kCheckTienDeviceCodeKey = 'check_tien_device_code';
const kCheckTienActivatedUntilKey = 'check_tien_activated_until';
const kCheckTienActivatedAtKey = 'check_tien_activated_at';
const kCheckTienBootKey = 'check_tien_boot';
const kCheckTienUnlockDays = 365;

/// Lưu khoá kích hoạt / mã máy. Tách khỏi sổ (không xuất file) để mã không theo bản sao lưu sang máy khác.
abstract class CheckTienStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class MemoryCheckTienStore implements CheckTienStore {
  final Map<String, String> data;
  MemoryCheckTienStore([Map<String, String>? data]) : data = data ?? {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
  @override
  Future<void> delete(String key) async => data.remove(key);
}

class CheckTienLock {
  final CheckTienStore secure;
  final CheckTienStore boot;
  final Random Function() rng;
  final DateTime Function() now;
  CheckTienLock({
    required this.secure,
    required this.boot,
    Random Function()? rng,
    DateTime Function()? now,
  })  : rng = rng ?? (() => Random.secure()),
        now = now ?? DateTime.now;

  /// 16 ký tự hex, không phải toàn 0.
  String generateDeviceCode([Random? r]) {
    final rand = r ?? rng();
    String code;
    do {
      final b = List<int>.generate(8, (_) => rand.nextInt(256));
      code = b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
    } while (RegExp(r'^0+$').hasMatch(code));
    return code;
  }

  /// Cài lại app (mất cờ boot) → tạo mã máy mới, kể cả khi kho lưu cũ còn sót.
  Future<void> rotateIfFreshInstall() async {
    if ((await boot.read(kCheckTienBootKey)) == '1') return;
    await secure.delete(kCheckTienDeviceCodeKey);
    await secure.delete(kCheckTienActivatedUntilKey);
    await secure.delete(kCheckTienActivatedAtKey);
    await boot.write(kCheckTienBootKey, '1');
  }

  Future<String> deviceCode() async {
    await rotateIfFreshInstall();
    var c = (await secure.read(kCheckTienDeviceCodeKey) ?? '').trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{16}$').hasMatch(c) || RegExp(r'^0+$').hasMatch(c)) {
      c = generateDeviceCode();
      await secure.write(kCheckTienDeviceCodeKey, c);
      await secure.delete(kCheckTienActivatedUntilKey);
      await secure.delete(kCheckTienActivatedAtKey);
    }
    return c;
  }

  Future<DateTime?> activatedUntil() async {
    final s = (await secure.read(kCheckTienActivatedUntilKey) ?? '').trim();
    return DateTime.tryParse(s);
  }

  Future<DateTime?> activatedAt() async {
    final s = (await secure.read(kCheckTienActivatedAtKey) ?? '').trim();
    return DateTime.tryParse(s);
  }

  /// Hết hạn thì xoá kích hoạt và tạo mã máy mới.
  Future<bool> isUnlocked() async {
    await rotateIfFreshInstall();
    final until = await activatedUntil();
    if (until == null) return false;
    if (!now().isBefore(until)) {
      await _expireAndRotate();
      return false;
    }
    // Phải còn mã máy (cùng mã lúc kích hoạt).
    final c = (await secure.read(kCheckTienDeviceCodeKey) ?? '').trim();
    if (!RegExp(r'^[0-9a-f]{16}$').hasMatch(c)) return false;
    return true;
  }

  Future<void> _expireAndRotate() async {
    await secure.delete(kCheckTienActivatedUntilKey);
    await secure.delete(kCheckTienActivatedAtKey);
    final c = generateDeviceCode();
    await secure.write(kCheckTienDeviceCodeKey, c);
  }

  /// Trả về null nếu đúng (đã mở 365 ngày), hoặc chuỗi lỗi tiếng Việt.
  Future<String?> tryActivate(String pasted) async {
    final code = await deviceCode();
    if (!activationKeyMatches(code, pasted)) return 'Mã kích hoạt không đúng';
    final t = now();
    final until = t.add(const Duration(days: kCheckTienUnlockDays));
    await secure.write(kCheckTienActivatedAtKey, t.toIso8601String());
    await secure.write(kCheckTienActivatedUntilKey, until.toIso8601String());
    return null;
  }
}
