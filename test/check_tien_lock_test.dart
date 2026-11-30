import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_nhap/check_tien_lock.dart';
import 'package:so_thu_nhap/activation_core.dart';

void main() {
  test('tạo mã 16 hex, không toàn 0; nhớ trên store', () async {
    final lock = CheckTienLock(secure: MemoryCheckTienStore(), boot: MemoryCheckTienStore()..data[kCheckTienBootKey] = '1');
    final a = await lock.deviceCode();
    expect(a, matches(r'^[0-9a-f]{16}$'));
    expect(a, isNot(matches(r'^0+$')));
    expect(await lock.deviceCode(), a);
    expect(await lock.isUnlocked(), isFalse);
  });

  test('cài mới (không có cờ boot) xoá mã cũ và tạo mã mới', () async {
    final secure = MemoryCheckTienStore({kCheckTienDeviceCodeKey: 'aaaaaaaaaaaaaaaa', kCheckTienActivatedUntilKey: DateTime(2099).toIso8601String()});
    final boot = MemoryCheckTienStore();
    final lock = CheckTienLock(secure: secure, boot: boot);
    final c = await lock.deviceCode();
    expect(c, isNot('aaaaaaaaaaaaaaaa'));
    expect(await lock.isUnlocked(), isFalse);
    expect(await boot.read(kCheckTienBootKey), '1');
  });

  test('kích hoạt đúng thì mở 365 ngày; sai thì báo lỗi', () async {
    final now = DateTime(2026, 11, 30, 17, 0);
    final lock = CheckTienLock(
      secure: MemoryCheckTienStore(),
      boot: MemoryCheckTienStore()..data[kCheckTienBootKey] = '1',
      now: () => now,
    );
    final code = await lock.deviceCode();
    expect(await lock.tryActivate('00${'11' * 32}'), 'Mã kích hoạt không đúng');
    expect(await lock.isUnlocked(), isFalse);
    expect(await lock.tryActivate(compressedPubKeyFromDeviceCode(code)), isNull);
    expect(await lock.isUnlocked(), isTrue);
    final until = await lock.activatedUntil();
    expect(until, DateTime(2027, 11, 30, 17, 0));
  });

  test('hết hạn thì khoá lại và ra mã máy mới', () async {
    var now = DateTime(2026, 11, 30);
    final lock = CheckTienLock(
      secure: MemoryCheckTienStore(),
      boot: MemoryCheckTienStore()..data[kCheckTienBootKey] = '1',
      now: () => now,
    );
    final old = await lock.deviceCode();
    await lock.tryActivate(compressedPubKeyFromDeviceCode(old));
    expect(await lock.isUnlocked(), isTrue);
    now = DateTime(2027, 11, 30); // đúng hạn, isBefore false
    expect(await lock.isUnlocked(), isFalse);
    final neu = await lock.deviceCode();
    expect(neu, isNot(old));
    expect(neu, matches(r'^[0-9a-f]{16}$'));
  });
}
