import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sodium/sodium.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:nidaa_app/crypto/nidaa_crypto.dart';
import 'package:nidaa_app/data/mesh_db.dart';
import 'package:nidaa_app/mesh/bluetooth_p2p_controller.dart';
import 'package:nidaa_app/mesh/gateway_sync.dart';
import 'package:nidaa_app/mesh/mesh_sync_engine.dart';

Future<MeshDb> _openMemoryDb(int Function() clock) async {
  final rawDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  final meshDb = MeshDb(nowEpochSeconds: clock);
  await meshDb.init(testDb: rawDb);
  return meshDb;
}

void main() {
  late Sodium sodium;
  late NidaaCrypto crypto;

  setUpAll(() async {
    sqfliteFfiInit();
    // LIBSODIUM_PATH lets the tests run off Linux (e.g. a libsodium.dll on Windows).
    final libPath = Platform.environment['LIBSODIUM_PATH'] ??
        '/usr/lib/x86_64-linux-gnu/libsodium.so.23';
    sodium = await SodiumInit.init(() => DynamicLibrary.open(libPath));
    crypto = NidaaCrypto(sodium);
  });

  test('DemoRole.allowPeerName enforces A <-> B <-> C route lock', () async {
    final db = await _openMemoryDb(() => 1796974000);
    final engine = MeshSyncEngine(
      db: db,
      crypto: crypto,
      sendWire: (_) async {},
      demoRole: DemoRole.phoneA,
    );

    expect(engine.allowPeerName('NIDAA_B'), isTrue);
    expect(engine.allowPeerName('NIDAA_C'), isFalse);

    engine.demoRole = DemoRole.phoneB;
    expect(engine.allowPeerName('NIDAA_A'), isTrue);
    expect(engine.allowPeerName('NIDAA_C'), isTrue);

    engine.demoRole = DemoRole.phoneC;
    expect(engine.allowPeerName('NIDAA_B'), isTrue);
    expect(engine.allowPeerName('NIDAA_A'), isFalse);

    await db.close();
  });

  test('End-to-end 3-phone store-and-forward, GatewaySync & auto-erasure', () async {
    const now = 1796974000;
    final dbA = await _openMemoryDb(() => now);
    final dbB = await _openMemoryDb(() => now);
    final dbC = await _openMemoryDb(() => now);

    late MeshSyncEngine engineA;
    late MeshSyncEngine engineB;
    late MeshSyncEngine engineC;

    String activeLink = 'AB';
    engineA = MeshSyncEngine(
      db: dbA,
      crypto: crypto,
      sendWire: (txt) async {
        if (activeLink == 'AB') await engineB.handleIncomingText(txt);
      },
    );
    engineB = MeshSyncEngine(
      db: dbB,
      crypto: crypto,
      sendWire: (txt) async {
        if (activeLink == 'AB') {
          await engineA.handleIncomingText(txt);
        } else if (activeLink == 'BC') {
          await engineC.handleIncomingText(txt);
        }
      },
    );
    engineC = MeshSyncEngine(
      db: dbC,
      crypto: crypto,
      sendWire: (txt) async {
        if (activeLink == 'BC') await engineB.handleIncomingText(txt);
      },
    );

    // 1. Phone A creates SOS offline (is_mine=1, h=0)
    const msgId = '550e8400e29b41d4a716446655440000';
    final hh = await dbA.getOrCreateHouseholdToken();
    final sosEnv = crypto.buildSealedEnvelope(
      messageId: msgId,
      kind: 'SOS',
      priority: 1,
      expiryEpoch: now + 48 * 3600,
      category: 'MED',
      severity: 3,
      lat: 36.71312,
      lon: 3.17934,
      accuracyMeters: 12,
      fixAgeSeconds: 4,
      peopleCount: 4,
      condition: 'TRAPPED',
      note: 'Elderly diabetic',
      householdToken: hh,
    );
    expect(await dbA.saveEnvelope(sosEnv, isMine: true), isTrue);

    // 2. Hop 1 (A -> B)
    activeLink = 'AB';
    await engineB.sendInventory();
    await engineA.sendInventory();

    final ferryAfterHop1 = await dbB.getFerryCounters();
    expect(ferryAfterHop1.relayedSos, equals(1));
    expect(ferryAfterHop1.receipts, equals(0));
    expect((await dbB.getActiveEnvelopesForWire()).first['h'], equals(1));

    // 3. Hop 2 (B -> C) & GatewaySync on Phone C
    activeLink = 'BC';
    await engineC.sendInventory();
    await engineB.sendInventory();

    expect((await dbC.getFerryCounters()).relayedSos, equals(1));
    expect((await dbC.getActiveEnvelopesForWire()).first['h'], equals(2));

    const signedAssignedReceipt = <String, dynamic>{
      'k': 'RCPT',
      'id': msgId,
      'st': 'ASSIGNED',
      'ts': 1796974485,
      'sig':
          'YFTvXAjY3Td8vyNPWe9+bUR1pkji75rnbFWSXGcIf0Fq3I99Qdw5ROBup7JuA2UFTTcmE1n+sUwRohuakJljAg==',
    };

    var p2pLeftBeforeUpload = false;
    Map<String, dynamic>? sentBody;
    Uri? sentUri;

    final mockHttp = MockClient((request) async {
      sentUri = request.url;
      sentBody = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'accepted_ids': [msgId],
          'rejected': [],
          'receipts': [signedAssignedReceipt],
        }),
        200,
      );
    });

    final gatewayC = GatewaySync(
      db: dbC,
      crypto: crypto,
      apiBaseUrl: 'http://192.168.1.42:8000',
      leaveP2pGroupBeforeUpload: () async {
        p2pLeftBeforeUpload = true;
      },
      httpClient: mockHttp,
      connectivityChecker: () async => true,
    );

    final syncRes = await gatewayC.syncWithServer();
    expect(p2pLeftBeforeUpload, isTrue);
    expect(sentUri.toString(), equals('http://192.168.1.42:8000/api/v1/mesh/sync'));
    expect(sentBody?['since'], equals(0));
    expect((sentBody?['envelopes'] as List).length, equals(1));
    expect(syncRes.uploaded, equals(1));
    expect(syncRes.newReceipts, equals(1));
    expect((await dbC.getFerryCounters()).relayedSos, equals(0));
    expect(await dbC.getLastSyncTs(), equals(1796974485));

    // 4. Return & Auto-Erasure (C -> B -> A)
    activeLink = 'BC';
    await engineB.sendInventory();
    final ferryAfterReceipt = await dbB.getFerryCounters();
    expect(ferryAfterReceipt.relayedSos, equals(0));
    expect(ferryAfterReceipt.receipts, equals(1));

    activeLink = 'AB';
    await engineA.sendInventory();
    final myReqs = await dbA.getMyRequests();
    expect(myReqs.length, equals(1));
    expect(myReqs.first['my_status'], equals('ASSIGNED'));

    await dbA.close();
    await dbB.close();
    await dbC.close();
  });

  test('B linked to A and C at once passes a new SOS and its receipt on without reconnecting', () async {
    const now = 1796974000;
    final dbA = await _openMemoryDb(() => now);
    final dbB = await _openMemoryDb(() => now);
    final dbC = await _openMemoryDb(() => now);

    late MeshSyncEngine engineA;
    late MeshSyncEngine engineB;
    late MeshSyncEngine engineC;
    // Both links stay up the whole time, as with real phones in range.
    engineA = MeshSyncEngine(db: dbA, crypto: crypto, sendWire: (t) => engineB.handleIncomingText(t));
    engineB = MeshSyncEngine(
      db: dbB,
      crypto: crypto,
      sendWire: (t) async {
        await engineA.handleIncomingText(t);
        await engineC.handleIncomingText(t);
      },
    );
    engineC = MeshSyncEngine(db: dbC, crypto: crypto, sendWire: (t) => engineB.handleIncomingText(t));

    // Links opened earlier with nothing to swap.
    await engineA.sendInventory();
    await engineC.sendInventory();

    // A sends an SOS afterwards: only A's own push happens, no new link
    // (this is what MeshSosService.send does).
    const msgId = '550e8400e29b41d4a716446655440000';
    final env = crypto.buildSealedEnvelope(
      messageId: msgId,
      priority: 1,
      expiryEpoch: now + 48 * 3600,
      category: 'MED',
      severity: 3,
      lat: 36.71312,
      lon: 3.17934,
      accuracyMeters: 12,
      fixAgeSeconds: 4,
      peopleCount: 4,
      condition: 'TRAPPED',
      note: '',
      householdToken: await dbA.getOrCreateHouseholdToken(),
    );
    expect(await dbA.saveEnvelope(env, isMine: true), isTrue);
    await engineA.shareOwnEnvelope(env);

    expect((await dbB.getFerryCounters()).relayedSos, equals(1));
    expect((await dbC.getFerryCounters()).relayedSos, equals(1), reason: 'B must pass it on to C');
    expect((await dbC.getActiveEnvelopesForWire()).first['h'], equals(2));
    expect((await dbA.getFerryCounters()).relayedSos, equals(0), reason: 'no echo back to A');

    // C (online) gets the platform's receipt: it reaches A through B at once.
    const receipt = <String, dynamic>{
      'k': 'RCPT',
      'id': msgId,
      'st': 'ASSIGNED',
      'ts': 1796974485,
      'sig':
          'YFTvXAjY3Td8vyNPWe9+bUR1pkji75rnbFWSXGcIf0Fq3I99Qdw5ROBup7JuA2UFTTcmE1n+sUwRohuakJljAg==',
    };
    expect(await dbC.saveVerifiedReceipt(receipt), isTrue);
    await engineC.forwardReceipt(receipt);

    expect((await dbB.getFerryCounters()).relayedSos, equals(0));
    expect((await dbC.getFerryCounters()).relayedSos, equals(0));
    expect((await dbA.getMyRequests()).first['my_status'], equals('ASSIGNED'));
    expect(await dbA.saveVerifiedReceipt(receipt), isFalse, reason: 'already held');

    await dbA.close();
    await dbB.close();
    await dbC.close();
  });

  test('BluetoothP2pController enforces DemoRole and relays frames to MeshSyncEngine', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const methodChannel = MethodChannel('nidaa/p2p');
    final recordedCalls = <MethodCall>[];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (call) async {
      recordedCalls.add(call);
      if (call.method == 'requestPermissions') return true;
      return null;
    });

    const now = 1796974000;
    final db = await _openMemoryDb(() => now);
    final bt = BluetoothP2pController();
    final engine = MeshSyncEngine(
      db: db,
      crypto: crypto,
      sendWire: bt.sendText,
    );
    bt.attachEngine(engine);
    await bt.setRole(DemoRole.phoneA);

    // Phone A blocks NIDAA_C via DemoRole route lock
    await bt.debugHandleNativeEvent({
      'type': 'peer_connected',
      'peerId': 'peer-c',
      'peerName': 'NIDAA_C',
    });
    expect(bt.connectedClientCount, equals(0));
    expect(
      recordedCalls.any(
        (c) => c.method == 'disconnectPeer' && (c.arguments as Map)['peerId'] == 'peer-c',
      ),
      isTrue,
    );

    // Phone A accepts NIDAA_B and sends INV over Bluetooth sendFrame
    await bt.debugHandleNativeEvent({
      'type': 'peer_connected',
      'peerId': 'peer-b',
      'peerName': 'NIDAA_B',
    });
    expect(bt.connectedClientCount, equals(1));
    expect(
      recordedCalls.any(
        (c) => c.method == 'sendFrame' && (c.arguments as Map)['peerId'] == 'peer-b',
      ),
      isTrue,
    );

    // Receiving an SOS frame from NIDAA_B stores it in MeshDb with h=1
    final env = crypto.buildSealedEnvelope(
      messageId: '770e8400e29b41d4a716446655440000',
      kind: 'SOS',
      priority: 1,
      expiryEpoch: now + 48 * 3600,
      category: 'WAT',
      severity: 3,
      lat: 36.71,
      lon: 3.17,
      accuracyMeters: 10,
      fixAgeSeconds: 2,
      peopleCount: 2,
      condition: 'NONE',
      note: 'Need water',
      householdToken: 'hh123',
    );
    await bt.debugHandleNativeEvent({
      'type': 'frame',
      'peerId': 'peer-b',
      'data': base64Encode(utf8.encode(jsonEncode(env))),
    });
    expect((await db.getFerryCounters()).relayedSos, equals(1));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    await db.close();
  });
}
