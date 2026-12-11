import 'dart:ffi';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sodium/sodium.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:nidaa_app/crypto/nidaa_crypto.dart';
import 'package:nidaa_app/data/mesh_db.dart';
import 'package:nidaa_app/main.dart';
import 'package:nidaa_app/mesh/gateway_sync.dart';
import 'package:nidaa_app/mesh/mesh_sync_engine.dart';
import 'package:nidaa_app/mesh/p2p_controller.dart';

class _FakeP2pController extends P2pTransportController {
  DemoRole _role = DemoRole.free;

  @override
  DemoRole get role => _role;
  @override
  bool get isHosting => false;
  @override
  bool get isScanning => false;
  @override
  bool get isConnectedToHost => false;
  @override
  int get connectedClientCount => 0;
  @override
  String get statusMessage => 'Idle (test)';
  @override
  List<DiscoveredPeer> get discoveredPeers => const [];
  @override
  List<String> get logs => const [];

  @override
  void attachEngine(MeshSyncEngine engine) {}
  @override
  Future<void> connectPeer(DiscoveredPeer peer) async {}
  @override
  Future<void> disconnectClient() async {}
  @override
  Future<void> sendText(String jsonText) async {}
  @override
  Future<void> setRole(DemoRole role) async {
    _role = role;
    notifyListeners();
  }

  @override
  Future<void> startHost() async {}
  @override
  Future<void> startScan() async {}
  @override
  Future<void> stopHost() async {}
  @override
  Future<void> stopScan() async {}
}

void main() {
  testWidgets('NidaaApp seals SOS locally when offline', (tester) async {
    sqfliteFfiInit();
    final sodium = await SodiumInit.init(
      () => DynamicLibrary.open('/usr/lib/x86_64-linux-gnu/libsodium.so.23'),
    );

    await tester.pumpWidget(
      NidaaApp(
        runtimeBuilder: () async {
          final rawDb = await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
          );
          final db = MeshDb();
          await db.init(testDb: rawDb);
          final crypto = NidaaCrypto(sodium);
          final p2p = _FakeP2pController();
          final engine = MeshSyncEngine(
            db: db,
            crypto: crypto,
            sendWire: p2p.sendText,
          );
          final gatewaySync = GatewaySync(
            db: db,
            crypto: crypto,
            httpClient: MockClient((_) async => http.Response('{}', 503)),
            connectivityChecker: () async => false,
          );
          return NidaaRuntime(
            sodium: sodium,
            db: db,
            crypto: crypto,
            p2p: p2p,
            engine: engine,
            gatewaySync: gatewaySync,
          );
        },
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Nidaa (نداء) Mesh'), findsOneWidget);
    final sendBtn = find.text('Send SOS (Internet First → Offline P2P)');
    expect(sendBtn, findsOneWidget);

    await tester.ensureVisible(sendBtn);
    await tester.pumpAndSettle();
    await tester.tap(sendBtn);
    await tester.pumpAndSettle();

    expect(find.textContaining('My SOS: 1'), findsOneWidget);
  });
}
