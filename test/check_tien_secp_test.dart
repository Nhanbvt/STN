import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_nhap/activation_core.dart';

void main() {
  test('secp256k1 vector: private key 1 → compressed G', () {
    const priv1 = '0000000000000000000000000000000000000000000000000000000000000001';
    expect(compressedPubKeyFromPrivHex(priv1), '0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798');
  });

  test('device hex maps to expected 32-byte private scalar (BE hex)', () {
    expect(privIntFromDeviceCode('0000000000000001'), BigInt.parse('42359', radix: 16));
    expect(privHexFromDeviceCode('0000000000000001'), '0000000000000000000000000000000000000000000000000000000000042359');
    expect(privHexFromDeviceCode('0000000000000000'), '0000000000000000000000000000000000000000000000000000000000042358');
    expect(privHexFromDeviceCode('a1b2c3d4e5f60718'), '000000000000000000000000000000000000000000000000a1b2c3d4e5fa2a70');
  });

  test('device code → compressed pubkey', () {
    expect(compressedPubKeyFromDeviceCode('0000000000000001'), '0282a70da5c3f590ffe88d3d48e8fc4a3017c56e52a0a9a6a01b99e60ab54bc6f8');
    expect(compressedPubKeyFromDeviceCode('0000000000000000'), '027dc4a92b0bde61e2dd0d680a7af45fc5f016e50e5a4c7d0d808ae527542d3902');
    expect(compressedPubKeyFromDeviceCode('a1b2c3d4e5f60718'), '02c5a180bea5c11d7dab7bf0befd445a6ceef3adf7ad97d7ff0794b0086b7e007c');
    expect(compressedPubKeyFromDeviceCode('ffffffffffffffff'), '03fd628ac5ac4caf35a3d2eef8ada6d8b789cbbe57253a751d85be9b6bdb535547');
    expect(compressedPubKeyFromDeviceCode('0000000000042358'), '036cdd2150550cd5a2e736105adb8b93da8d9d3386fcf91cdeb7e5f8515e422972');
  });

  test('scalar is integer add, not hex string concat', () {
    expect(privHexFromDeviceCode('0000000000000001'), isNot('0000000000000000000000000000000000000000000000000000000127119201'));
  });

  test('activationKeyMatches: hoa thường, khoảng trắng; sai thì false', () {
    const code = 'a1b2c3d4e5f60718';
    const pub = '02c5a180bea5c11d7dab7bf0befd445a6ceef3adf7ad97d7ff0794b0086b7e007c';
    expect(activationKeyMatches(code, pub), isTrue);
    expect(activationKeyMatches(code, pub.toUpperCase()), isTrue);
    expect(activationKeyMatches(code, '  $pub  '), isTrue);
    expect(activationKeyMatches(code, '02${'ab' * 32}'), isFalse);
    expect(activationKeyMatches(code, 'not-a-key'), isFalse);
  });
}
