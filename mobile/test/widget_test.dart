import 'dart:ffi';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium.dart';
import 'package:nidaa_app/crypto/nidaa_crypto.dart';
import 'package:nidaa_app/main.dart';
import 'package:nidaa_app/p2p/message_store.dart';
import 'package:nidaa_app/p2p/p2p_mesh_service.dart';
import 'package:nidaa_app/p2p/p2p_transport.dart';
import 'package:nidaa_app/sync/wifi_sync_service.dart';

void main() {
  testWidgets('NidaaApp renders SOS composer and P2P queue', (tester) async {
    final sodium = await SodiumInit.init(
      () => DynamicLibrary.open('/usr/lib/x86_64-linux-gnu/libsodium.so.23'),
    );

    await tester.pumpWidget(
      NidaaApp(
        runtimeBuilder: () async {
          final crypto = NidaaCrypto(sodium);
          final store = MessageStore();
          final transport = InMemoryP2pTransport('local');
          final mesh = P2pMeshService(
            sodium: sodium,
            crypto: crypto,
            store: store,
            transport: transport,
          );
          final sync = WifiSyncService(
            crypto: crypto,
            store: store,
            meshService: mesh,
          );
          return NidaaRuntime(
            sodium: sodium,
            crypto: crypto,
            store: store,
            transport: transport,
            meshService: mesh,
            syncService: sync,
          );
        },
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Nidaa P2P Mesh'), findsOneWidget);
    final sendBtn = find.text('Encrypt & Broadcast SOS over Bluetooth P2P');
    expect(sendBtn, findsOneWidget);

    await tester.ensureVisible(sendBtn);
    await tester.pumpAndSettle();
    await tester.tap(sendBtn);
    await tester.pumpAndSettle();

    expect(find.textContaining('Queue: 1'), findsOneWidget);
  });
}
