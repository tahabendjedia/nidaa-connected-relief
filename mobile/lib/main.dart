import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:sodium_libs/sodium_libs.dart';
import 'crypto/nidaa_crypto.dart';
import 'p2p/message_store.dart';
import 'p2p/p2p_mesh_service.dart';
import 'p2p/p2p_transport.dart';
import 'sync/wifi_sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NidaaApp());
}

class NidaaApp extends StatelessWidget {
  final Future<NidaaRuntime> Function()? runtimeBuilder;

  const NidaaApp({super.key, this.runtimeBuilder});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nidaa P2P Mesh',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB71C1C),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: NidaaHomeScreen(runtimeBuilder: runtimeBuilder),
    );
  }
}

class NidaaRuntime {
  final Sodium sodium;
  final NidaaCrypto crypto;
  final MessageStore store;
  final P2pTransport transport;
  final P2pMeshService meshService;
  final WifiSyncService syncService;

  NidaaRuntime({
    required this.sodium,
    required this.crypto,
    required this.store,
    required this.transport,
    required this.meshService,
    required this.syncService,
  });

  static Future<NidaaRuntime> createDefault() async {
    final sodium = await SodiumInit.init();
    final crypto = NidaaCrypto(sodium);
    final transport = AndroidBluetoothP2pTransport();

    File? storeFile;
    try {
      final dir = await transport.getAppDataDir();
      if (dir != null && dir.isNotEmpty) {
        storeFile = File('$dir/nidaa_p2p_queue.json');
      }
    } catch (_) {
      // Fallback to in-memory store on non-Android platforms
    }

    final store = MessageStore(storageFile: storeFile);
    await store.load();

    final meshService = P2pMeshService(
      sodium: sodium,
      crypto: crypto,
      store: store,
      transport: transport,
    );

    final syncService = WifiSyncService(
      crypto: crypto,
      store: store,
      meshService: meshService,
    )..startAutoSync();

    return NidaaRuntime(
      sodium: sodium,
      crypto: crypto,
      store: store,
      transport: transport,
      meshService: meshService,
      syncService: syncService,
    );
  }

  void dispose() {
    syncService.dispose();
    meshService.dispose();
    unawaited(transport.dispose());
    store.dispose();
  }
}

class NidaaHomeScreen extends StatefulWidget {
  final Future<NidaaRuntime> Function()? runtimeBuilder;

  const NidaaHomeScreen({super.key, this.runtimeBuilder});

  @override
  State<NidaaHomeScreen> createState() => _NidaaHomeScreenState();
}

class _NidaaHomeScreenState extends State<NidaaHomeScreen> {
  NidaaRuntime? _runtime;
  String? _initError;

  String _category = 'MEDICAL';
  int _priority = 1;
  int _peopleCount = 1;

  final _noteCtrl = TextEditingController(text: 'Elderly diabetic, insulin needed');
  final _latCtrl = TextEditingController(text: '36.71312');
  final _lonCtrl = TextEditingController(text: '3.17934');
  final _serverUrlCtrl = TextEditingController(text: 'https://api.nidaa.example');

  @override
  void initState() {
    super.initState();
    _initRuntime();
  }

  Future<void> _initRuntime() async {
    try {
      final builder = widget.runtimeBuilder ?? NidaaRuntime.createDefault;
      final rt = await builder();
      if (!mounted) {
        rt.dispose();
        return;
      }
      setState(() {
        _runtime = rt;
      });
      await rt.meshService.refreshWifiState();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _initError = e.toString();
      });
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _latCtrl.dispose();
    _lonCtrl.dispose();
    _serverUrlCtrl.dispose();
    _runtime?.dispose();
    super.dispose();
  }

  String _randomUuidV4(Sodium sodium) {
    final bytes = sodium.randombytes.buf(16);
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int start, int end) => bytes
        .sublist(start, end)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }

  Future<void> _sendSos() async {
    final rt = _runtime;
    if (rt == null) return;

    final lat = double.tryParse(_latCtrl.text.trim()) ?? 0.0;
    final lon = double.tryParse(_lonCtrl.text.trim()) ?? 0.0;

    final envelope = rt.crypto.buildSealedEnvelope(
      packetId: _randomUuidV4(rt.sodium),
      priority: _priority,
      ttl: 5,
      category: _category,
      lat: lat,
      lon: lon,
      accuracyMeters: 12.5,
      peopleCount: _peopleCount,
      note: _noteCtrl.text.trim(),
    );

    final sizeBytes = utf8.encode(jsonEncode(envelope)).length;
    await rt.meshService.enqueueLocalEnvelope(envelope);

    if (rt.meshService.isWifiConnected) {
      unawaited(rt.syncService.syncNow());
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Sealed $_category queued ($sizeBytes B) • '
          '${rt.meshService.isWifiConnected ? "Syncing over Wi-Fi" : "Relaying via Bluetooth P2P"}',
        ),
      ),
    );
  }

  Future<void> _toggleRelay() async {
    final rt = _runtime;
    if (rt == null) return;
    if (rt.meshService.isRunning) {
      await rt.meshService.stop();
    } else {
      await rt.meshService.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rt = _runtime;
    if (_initError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Nidaa P2P Mesh')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Crypto initialization error:\n$_initError'),
          ),
        ),
      );
    }

    if (rt == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return AnimatedBuilder(
      animation: Listenable.merge([rt.meshService, rt.store, rt.syncService]),
      builder: (context, _) {
        final mesh = rt.meshService;
        final store = rt.store;
        final sync = rt.syncService;

        return DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Nidaa P2P Mesh'),
              actions: [
                IconButton(
                  tooltip: mesh.isRunning
                      ? 'Stop Bluetooth P2P'
                      : 'Start Bluetooth P2P',
                  onPressed: _toggleRelay,
                  icon: Icon(
                    mesh.isRunning
                        ? Icons.bluetooth_connected
                        : Icons.bluetooth_disabled,
                    color: mesh.isRunning ? Colors.blue : Colors.grey,
                  ),
                ),
                IconButton(
                  tooltip: 'Sync to Server (Wi-Fi)',
                  onPressed: sync.isSyncing ? null : () => sync.syncNow(),
                  icon: Icon(
                    mesh.isWifiConnected ? Icons.wifi : Icons.wifi_off,
                    color: mesh.isWifiConnected ? Colors.green : Colors.orange,
                  ),
                ),
              ],
              bottom: const TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.sos), text: 'Send SOS'),
                  Tab(icon: Icon(Icons.inventory_2_outlined), text: 'Queue'),
                  Tab(icon: Icon(Icons.hub_outlined), text: 'P2P & Wi-Fi'),
                ],
              ),
            ),
            body: Column(
              children: [
                _StatusHeader(
                  isP2pRunning: mesh.isRunning,
                  peerCount: mesh.connectedPeers.length,
                  isWifiConnected: mesh.isWifiConnected,
                  pendingCount: store.pendingEnvelopeIds.length,
                  receiptCount: store.allReceipts.length,
                  syncStatus: sync.lastSyncStatus,
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _buildComposerTab(),
                      _buildQueueTab(store),
                      _buildNetworkTab(mesh, sync),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildComposerTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<String>(
          initialValue: _category,
          decoration: const InputDecoration(
            labelText: 'Category',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'MEDICAL', child: Text('MEDICAL')),
            DropdownMenuItem(value: 'WATER', child: Text('WATER')),
            DropdownMenuItem(value: 'FOOD', child: Text('FOOD')),
            DropdownMenuItem(value: 'SHELTER', child: Text('SHELTER')),
          ],
          onChanged: (v) => setState(() => _category = v ?? 'MEDICAL'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _priority,
                decoration: const InputDecoration(
                  labelText: 'Priority',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 - CRITICAL_SOS')),
                  DropdownMenuItem(value: 2, child: Text('2 - URGENT_AID')),
                  DropdownMenuItem(value: 3, child: Text('3 - STANDARD')),
                ],
                onChanged: (v) => setState(() => _priority = v ?? 1),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 120,
              child: DropdownButtonFormField<int>(
                initialValue: _peopleCount,
                decoration: const InputDecoration(
                  labelText: 'People',
                  border: OutlineInputBorder(),
                ),
                items: List.generate(
                  10,
                  (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1}')),
                ),
                onChanged: (v) => setState(() => _peopleCount = v ?? 1),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _noteCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Note (encrypted inside sealed_payload)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _latCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Latitude',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _lonCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Longitude',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _sendSos,
          icon: const Icon(Icons.lock_outline),
          label: const Text('Encrypt & Broadcast SOS over Bluetooth P2P'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
        ),
      ],
    );
  }

  Widget _buildQueueTab(MessageStore store) {
    final items = store.allEnvelopes;
    if (items.isEmpty) {
      return const Center(
        child: Text('No cached envelopes in the store-and-forward queue.'),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = items[index];
        final byteSize = utf8.encode(jsonEncode(item.envelope)).length;
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor:
                  item.isSynced ? Colors.green.shade100 : Colors.red.shade100,
              child: Text('P${item.priority}'),
            ),
            title: Text(
              'P${item.priority} • ${item.packetId.substring(0, 8)}… ($byteSize B)',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '${item.isLocalOrigin ? "Local" : "Relayed"} • Hops: ${item.hops} • TTL: ${item.ttl} • Status: ${item.status}',
            ),
            trailing: Icon(
              item.isSynced ? Icons.verified : Icons.bluetooth_searching,
              color: item.isSynced ? Colors.green : Colors.orange,
            ),
          ),
        );
      },
    );
  }

  Widget _buildNetworkTab(P2pMeshService mesh, WifiSyncService sync) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'FastAPI Sync Server (used when Wi-Fi is reached)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _serverUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Server Base URL',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: sync.updateServerUrl,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _toggleRelay,
                        icon: Icon(
                          mesh.isRunning ? Icons.stop : Icons.play_arrow,
                        ),
                        label: Text(
                          mesh.isRunning
                              ? 'Stop Bluetooth Relay'
                              : 'Start Bluetooth Relay',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: sync.isSyncing ? null : () => sync.syncNow(),
                        icon: const Icon(Icons.sync),
                        label: const Text('Sync Wi-Fi Now'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Connected Bluetooth Peers (${mesh.connectedPeers.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (mesh.connectedPeers.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text('Scanning for nearby Nidaa devices over Bluetooth…'),
            ),
          )
        else
          ...mesh.connectedPeers.map(
            (peer) => Card(
              child: ListTile(
                leading: Icon(
                  peer.linkEncrypted ? Icons.enhanced_encryption : Icons.sync,
                  color: peer.linkEncrypted ? Colors.green : Colors.orange,
                ),
                title: Text(peer.peerName ?? peer.peerId),
                subtitle: Text(
                  peer.linkEncrypted
                      ? 'X25519 + SecretBox encrypted link'
                      : 'Completing key exchange…',
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Text(
          'Protocol Activity Log',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (mesh.logs.isEmpty)
          const Text('No events yet.')
        else
          ...mesh.logs.map(
            (line) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                line,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ),
      ],
    );
  }
}

class _StatusHeader extends StatelessWidget {
  final bool isP2pRunning;
  final int peerCount;
  final bool isWifiConnected;
  final int pendingCount;
  final int receiptCount;
  final String syncStatus;

  const _StatusHeader({
    required this.isP2pRunning,
    required this.peerCount,
    required this.isWifiConnected,
    required this.pendingCount,
    required this.receiptCount,
    required this.syncStatus,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Chip(
            avatar: Icon(
              Icons.bluetooth,
              size: 16,
              color: isP2pRunning ? Colors.blue : Colors.grey,
            ),
            label: Text(
              isP2pRunning ? 'P2P ON ($peerCount peers)' : 'P2P OFF',
            ),
          ),
          Chip(
            avatar: Icon(
              isWifiConnected ? Icons.wifi : Icons.wifi_off,
              size: 16,
              color: isWifiConnected ? Colors.green : Colors.orange,
            ),
            label: Text(isWifiConnected ? 'Wi-Fi Ready' : 'Offline Relay'),
          ),
          Text(
            'Queue: $pendingCount • Receipts: $receiptCount • $syncStatus',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
