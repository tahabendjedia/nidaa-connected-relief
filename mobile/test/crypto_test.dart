import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium.dart';
import 'package:nidaa_app/crypto/nidaa_crypto.dart';

void main() {
  late Sodium sodium;
  late NidaaCrypto crypto;

  setUpAll(() async {
    sodium = await SodiumInit.init(
      () => DynamicLibrary.open('/usr/lib/x86_64-linux-gnu/libsodium.so.23'),
    );
    crypto = NidaaCrypto(sodium);
  });

  test('Build blind-relay sealed envelope matching FastAPI contract', () {
    final envelope = crypto.buildSealedEnvelope(
      messageId: '550e8400e29b41d4a716446655440000',
      kind: 'SOS',
      priority: 1,
      expiryEpoch: 1797113400,
      hops: 0,
      category: 'MED',
      severity: 3,
      lat: 36.71312,
      lon: 3.17934,
      accuracyMeters: 12,
      fixAgeSeconds: 4,
      peopleCount: 4,
      condition: 'TRAPPED',
      note: 'Elderly diabetic, insulin needed',
      householdToken: '9b1deb4d3b7d4bad9bdd2b0d7b3dcb6d',
    );

    expect(
      envelope.keys.toSet(),
      equals({'v', 'id', 'k', 'p', 'exp', 'h', 'b'}),
    );
    expect(envelope['v'], equals(1));
    expect(envelope['id'], equals('550e8400e29b41d4a716446655440000'));
    expect(envelope['k'], equals('SOS'));
    expect(envelope['p'], equals(1));
    expect(envelope['exp'], equals(1797113400));
    expect(envelope['h'], equals(0));
  });

  test('Decrypt sealed body and reject outer header tampering', () {
    final serverKeys = sodium.crypto.box.keyPair();
    const id = '550e8400e29b41d4a716446655440000';
    const exp = 1797113400;

    final body = {
      'id': id,
      'p': 1,
      'exp': exp,
      'cat': 'MED',
      'sev': 3,
      'lat': 36.71312,
      'lon': 3.17934,
      'acc': 12,
      'age': 4,
      'n': 4,
      'cnd': 'TRAPPED',
      'nt': 'Insulin needed',
      'hh': '9b1deb4d3b7d4bad9bdd2b0d7b3dcb6d',
    };
    final sealed = sodium.crypto.box.seal(
      message: Uint8List.fromList(utf8.encode(jsonEncode(body))),
      publicKey: serverKeys.publicKey,
    );

    final envelope = {
      'v': 1,
      'id': id,
      'k': 'SOS',
      'p': 1,
      'exp': exp,
      'h': 2,
      'b': base64Encode(sealed),
    };

    final decrypted = crypto.decryptSealedEnvelope(
      envelope,
      publicKey: serverKeys.publicKey,
      secretKey: serverKeys.secretKey,
    );
    expect(decrypted['cat'], equals('MED'));
    expect(decrypted['hh'], equals('9b1deb4d3b7d4bad9bdd2b0d7b3dcb6d'));

    final tampered = Map<String, dynamic>.from(envelope)..['p'] = 3;
    expect(
      () => crypto.decryptSealedEnvelope(
        tampered,
        publicKey: serverKeys.publicKey,
        secretKey: serverKeys.secretKey,
      ),
      throwsFormatException,
    );

    serverKeys.secretKey.dispose();
  });

  test('Verify valid Ed25519 receipt and reject forged status', () {
    const validReceipt = <String, dynamic>{
      'k': 'RCPT',
      'id': '550e8400e29b41d4a716446655440000',
      'st': 'ASSIGNED',
      'ts': 1796974485,
      'sig':
          'YFTvXAjY3Td8vyNPWe9+bUR1pkji75rnbFWSXGcIf0Fq3I99Qdw5ROBup7JuA2UFTTcmE1n+sUwRohuakJljAg==',
    };

    expect(crypto.verifyReceipt(validReceipt), isTrue);

    final forged = Map<String, dynamic>.from(validReceipt)..['st'] = 'DELIVERED';
    expect(crypto.verifyReceipt(forged), isFalse);
  });
}
