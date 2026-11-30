import 'package:pointycastle/ecc/curves/secp256k1.dart';

/// Pure Dart (no Flutter). Copied by the owner key tool.
int _addend() {
  const p = [2, 7, 1, 1, 9, 2];
  var n = 0;
  for (final d in p) {
    n = n * 10 + d;
  }
  return n;
}

String _normHex(String raw) => raw.trim().toLowerCase().replaceAll(RegExp(r'[^0-9a-f]'), '');

List<int> _hexToBytes(String hex) {
  final h = _normHex(hex);
  if (h.length.isOdd) throw const FormatException('bad hex');
  return [for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];
}

String _hex(List<int> b) => b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

/// Integer private scalar derived from a 16-hex device code.
BigInt privIntFromDeviceCode(String deviceCode) {
  final h = _normHex(deviceCode);
  if (h.length != 16) throw const FormatException('bad device');
  return BigInt.parse(h, radix: 16) + BigInt.from(_addend());
}

/// 32-byte big-endian private key as 64 hex chars.
String privHexFromDeviceCode(String deviceCode) =>
    privIntFromDeviceCode(deviceCode).toRadixString(16).padLeft(64, '0');

/// Bitcoin compressed public key (66 hex, 02/03) from a 32-byte private key hex.
String compressedPubKeyFromPrivHex(String privHex) {
  final h = _normHex(privHex);
  if (h.length != 64) throw const FormatException('bad priv');
  final d = BigInt.parse(h, radix: 16);
  final params = ECCurve_secp256k1();
  if (d < BigInt.one || d >= params.n) throw const FormatException('bad priv');
  final q = params.G * d;
  if (q == null || q.x == null || q.y == null) throw const FormatException('bad pub');
  final x = q.x!.toBigInteger()!;
  final y = q.y!.toBigInteger()!;
  final prefix = y.isEven ? 0x02 : 0x03;
  return _hex([prefix, ..._hexToBytes(x.toRadixString(16).padLeft(64, '0'))]);
}

/// 16-hex device code → compressed public key (66 hex).
String compressedPubKeyFromDeviceCode(String deviceCode) =>
    compressedPubKeyFromPrivHex(privHexFromDeviceCode(deviceCode));

/// Compare a pasted key with the compressed public key of [deviceCode].
/// Case-insensitive, ignores whitespace. Never logs inputs or intermediates.
bool activationKeyMatches(String deviceCode, String pasted) {
  final got = _normHex(pasted);
  if (got.length != 66 || got[0] != '0' || (got[1] != '2' && got[1] != '3')) return false;
  try {
    return got == compressedPubKeyFromDeviceCode(deviceCode);
  } catch (_) {
    return false;
  }
}
