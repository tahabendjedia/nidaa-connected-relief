import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium.dart';
import 'package:nidaa_app/crypto/nidaa_crypto.dart';
import 'package:nidaa_app/p2p/message_store.dart';
import 'package:nidaa_app/p2p/p2p_link_cipher.dart';
import 'package:nidaa_app/p2p/p2p_mesh_service.dart';
import 'package:nidaa_app/p2p/p2p_transport.dart';
import 'package:nidaa_app/sync/wifi_sync_service.dart';

void main() {
  late Sodium sodium;

  setUpAll(() async {
    sodium = await SodiumInit.init(
      () => DynamicLibrary.open('/usr/lib/x86_64-linux-gnu/libsodium.so.23'),
    );
  });

  test('NidaaCrypto seals and decrypts Blueprint plaintext JSON', () {
    final serverBoxKeys = sodium.crypto.box.keyPair();
    final crypto = NidaaCrypto(sodium);

    final body = {
      'cat': 'MEDICAL',
      'lat': 36.71312,
      'lon': 3.17934,
      'acc': 12.5,
      'people': 4,
      'note': 'Elderly diabetic, insulin needed',
    };
    final sealed = sodium.crypto.box.seal(
      message: Uint8List.fromList(utf8.encode(jsonEncode(body))),
      publicKey: serverBoxKeys.publicKey,
    );
    final envelope = {
      'packet_id': '550e8400-e29b-41d4-a716-446655440000',
      'priority': 1,
      'ttl': 5,
      'hops': 1,
      'created_at': 1796940600,
      'sealed_payload': base64Encode(sealed),
    };

    final decrypted = crypto.decryptSealedEnvelope(
      envelope,
      publicKey: serverBoxKeys.publicKey,
      secretKey: serverBoxKeys.secretKey,
    );
    expect(decrypted['cat'], equals('MEDICAL'));
    expect(decrypted['people'], equals(4));
    expect(decrypted['acc'], equals(12.5));
    expect(decrypted['note'], equals('Elderly diabetic, insulin needed'));

    serverBoxKeys.secretKey.dispose();
  });

  test('P2pLinkSession encrypts frames, rejects tampering and replays', () {
    final alice = P2pLinkSession(sodium);
    final bob = P2pLinkSession(sodium);

    alice.completeHandshake(bob.buildHelloPacket());
    bob.completeHandshake(alice.buildHelloPacket());

    final msg = Uint8List.fromList(utf8.encode('{"t":"ENV","packet_id":"abc"}'));
    final wire = alice.encryptFrame(msg);

    // Wire must not expose plaintext JSON
    expect(utf8.decode(wire, allowMalformed: true).contains('ENV'), isFalse);

    final decrypted = bob.decryptFrame(wire);
    expect(utf8.decode(decrypted), equals('{"t":"ENV","packet_id":"abc"}'));

    // Replay attack must fail
    expect(() => bob.decryptFrame(wire), throwsFormatException);

    // Tampered ciphertext must fail Poly1305 authentication
    final msg2 = Uint8List.fromList(utf8.encode('{"t":"INV"}'));
    final wire2 = alice.encryptFrame(msg2);
    wire2[wire2.length - 1] ^= 0xFF;
    expect(() => bob.decryptFrame(wire2), throwsA(anything));

    alice.dispose();
    bob.dispose();
  });

  test('Multi-hop encrypted Bluetooth relay until Wi-Fi sync & verified RCPT propagation', () async {
    final crypto = NidaaCrypto(sodium);
    final wireFramesObserved = <Uint8List>[];

    const nowEpoch = 1796974000;
    int clock() => nowEpoch;

    final storeA = MessageStore(nowEpochSeconds: clock);
    final storeB = MessageStore(nowEpochSeconds: clock);
    final storeC = MessageStore(nowEpochSeconds: clock);

    final transportA = InMemoryP2pTransport(
      'phoneA',
      onWireSend: (_, _, bytes) => wireFramesObserved.add(bytes),
    );
    final transportB = InMemoryP2pTransport(
      'phoneB',
      onWireSend: (_, _, bytes) => wireFramesObserved.add(bytes),
    );
    final transportC = InMemoryP2pTransport(
      'phoneC',
      onWireSend: (_, _, bytes) => wireFramesObserved.add(bytes),
    );

    final meshA = P2pMeshService(
      sodium: sodium,
      crypto: crypto,
      store: storeA,
      transport: transportA,
    );
    final meshB = P2pMeshService(
      sodium: sodium,
      crypto: crypto,
      store: storeB,
      transport: transportB,
    );
    final meshC = P2pMeshService(
      sodium: sodium,
      crypto: crypto,
      store: storeC,
      transport: transportC,
    );

    await meshA.start();
    await meshB.start();
    await meshC.start();

    const validReceipt = <String, dynamic>{
      'k': 'RCPT',
      'id': '550e8400e29b41d4a716446655440000',
      'st': 'ASSIGNED',
      'ts': 1796974485,
      'sig':
          'YFTvXAjY3Td8vyNPWe9+bUR1pkji75rnbFWSXGcIf0Fq3I99Qdw5ROBup7JuA2UFTTcmE1n+sUwRohuakJljAg==',
    };

    final uploadedToServer = <Map<String, dynamic>>[];
    final syncC = WifiSyncService(
      crypto: crypto,
      store: storeC,
      meshService: meshC,
      customUploader: (envelopes) async {
        uploadedToServer.addAll(envelopes);
        return [validReceipt];
      },
    );

    // 1. Phone A creates SOS offline and sends over Bluetooth to Phone B
    transportA.connectTo(transportB);
    await pumpEventQueue();

    final sosEnvelope = crypto.buildSealedEnvelope(
      packetId: '550e8400e29b41d4a716446655440000',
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
    await meshA.enqueueLocalEnvelope(sosEnvelope);
    await pumpEventQueue();

    // Phone B now holds the sealed envelope (hops=1, ttl=4)
    expect(storeB.pendingEnvelopeIds, contains('550e8400e29b41d4a716446655440000'));
    expect(storeB.allEnvelopes.first.hops, equals(1));
    expect(storeB.allEnvelopes.first.ttl, equals(4));

    // Verify all non-HELLO wire frames were encrypted (no plaintext JSON leaked)
    final nonHelloFrames = wireFramesObserved
        .where((f) => !P2pLinkSession.isHelloPacket(f))
        .toList();
    expect(nonHelloFrames, isNotEmpty);
    for (final frame in nonHelloFrames) {
      final text = utf8.decode(frame, allowMalformed: true);
      expect(text.contains('550e8400e29b41d4a716446655440000'), isFalse);
      expect(text.contains('sealed_payload'), isFalse);
    }

    // 2. Phone B moves into range of Phone C and relays over Bluetooth (hops=2, ttl=3)
    transportB.connectTo(transportC);
    await pumpEventQueue();
    expect(storeC.pendingEnvelopeIds, contains('550e8400e29b41d4a716446655440000'));
    expect(storeC.allEnvelopes.first.hops, equals(2));
    expect(storeC.allEnvelopes.first.ttl, equals(3));

    // 3. Phone C reaches Wi-Fi -> uploads sealed envelope & gets signed RCPT
    transportC.setWifiConnected(true);
    await pumpEventQueue(times: 100);

    expect(uploadedToServer.length, equals(1));
    expect(uploadedToServer.first['packet_id'], equals('550e8400e29b41d4a716446655440000'));

    // Relay C purged its cached SOS copy after verifying receipt, and propagated
    // the verified RCPT back through B -> A over Bluetooth!
    expect(storeC.pendingEnvelopeIds, isEmpty);
    expect(storeB.pendingEnvelopeIds, isEmpty);
    expect(storeA.allEnvelopes.first.status, equals('ASSIGNED'));
    expect(storeA.allEnvelopes.first.isSynced, isTrue);

    // 4. Forged receipt is rejected
    final forgedReceipt = Map<String, dynamic>.from(validReceipt)
      ..['st'] = 'CANCELLED';
    expect(await storeA.applyVerifiedReceipt(forgedReceipt, crypto), isFalse);
    expect(storeA.allEnvelopes.first.status, equals('ASSIGNED'));

    syncC.dispose();
    meshA.dispose();
    meshB.dispose();
    meshC.dispose();
    await transportA.dispose();
    await transportB.dispose();
    await transportC.dispose();
  });
}
