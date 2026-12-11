import 'dart:convert';
import 'dart:ffi';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium.dart';
import 'package:nidaa_app/crypto/nidaa_crypto.dart';

void main() {
  test('Build blind-relay sealed envelope matching locked Blueprint contract', () async {
    final sodium = await SodiumInit.init(
      () => DynamicLibrary.open('/usr/lib/x86_64-linux-gnu/libsodium.so.23'),
    );
    final crypto = NidaaCrypto(sodium);

    final envelope = crypto.buildSealedEnvelope(
      packetId: '550e8400-e29b-41d4-a716-446655440000',
      priority: 1,
      ttl: 5,
      hops: 0,
      createdAt: 1796940600,
      category: 'MEDICAL',
      lat: 36.71312,
      lon: 3.17934,
      accuracyMeters: 12.5,
      peopleCount: 4,
      note: 'Elderly diabetic, insulin needed',
    );

    expect(
      envelope.keys.toSet(),
      equals({
        'packet_id',
        'priority',
        'ttl',
        'hops',
        'created_at',
        'sealed_payload',
      }),
    );
    expect(envelope['packet_id'], equals('550e8400-e29b-41d4-a716-446655440000'));
    expect(envelope['priority'], equals(1));
    expect(envelope['ttl'], equals(5));
    expect(envelope['hops'], equals(0));
    expect(envelope['created_at'], equals(1796940600));

    final byteLength = utf8.encode(jsonEncode(envelope)).length;
    expect(byteLength, lessThan(450));
  });
}
