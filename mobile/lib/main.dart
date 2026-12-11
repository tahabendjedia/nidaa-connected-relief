import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sodium_libs/sodium_libs.dart';
import 'crypto/nidaa_crypto.dart';
import 'data/mesh_db.dart';
import 'mesh/gateway_sync.dart';
import 'mesh/mesh_sync_engine.dart';
import 'mesh/p2p_controller.dart';
import 'mesh/sos_sender.dart';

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
      title: 'Nidaa (نداء) Mesh',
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
  final MeshDb db;
  final NidaaCrypto crypto;
  final P2pTransportController p2p;
  final MeshSyncEngine engine;
  final GatewaySync gatewaySync;
  final VoidCallback? onEngineStateChanged;

  NidaaRuntime({
    required this.sodium,
    required this.db,
    required this.crypto,
    required this.p2p,
    required this.engine,
    required this.gatewaySync,
    this.onEngineStateChanged,
  });

  static Future<NidaaRuntime> createDefault({
    void Function()? onStateChanged,
  }) async {
    final sodium = await SodiumInit.init();
    final db = MeshDb();
    await db.init();
    await db.getOrCreateHouseholdToken();

    final savedUrl = await db.getApiBaseUrl();
    final crypto = NidaaCrypto(sodium);
    final p2p = DualP2pController();

    final engine = MeshSyncEngine(
      db: db,
      crypto: crypto,
      sendWire: p2p.sendText,
      onStateChanged: onStateChanged,
    );
    p2p.attachEngine(engine);

    final gatewaySync = GatewaySync(
      db: db,
      crypto: crypto,
      apiBaseUrl: (savedUrl != null && savedUrl.isNotEmpty)
          ? savedUrl
          : GatewaySync.defaultApiBaseUrl,
      leaveP2pGroupBeforeUpload: p2p.leaveWifiDirectGroupBeforeUpload,
    );

    return NidaaRuntime(
      sodium: sodium,
      db: db,
      crypto: crypto,
      p2p: p2p,
      engine: engine,
      gatewaySync: gatewaySync,
      onEngineStateChanged: onStateChanged,
    );
  }

  void dispose() {
    p2p.dispose();
    unawaited(db.close());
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

  String _category = 'MED';
  int _severity = 3;
  int _peopleCount = 1;
  String _condition = 'NONE';
  int _accuracyMeters = 15;
  int _fixAgeSeconds = 0;

  final _noteCtrl = TextEditingController();
  final _latCtrl = TextEditingController(text: '36.71312');
  final _lonCtrl = TextEditingController(text: '3.17934');
  final _serverUrlCtrl = TextEditingController(
    text: GatewaySync.defaultApiBaseUrl,
  );

  String _householdToken = '';
  List<Map<String, dynamic>> _myRequests = const [];
  ({int relayedSos, int receipts}) _ferryCounters = (relayedSos: 0, receipts: 0);
  bool _isSyncing = false;
  bool _isLocating = false;
  String _gatewaySummary = 'Not synced yet';

  @override
  void initState() {
    super.initState();
    _initRuntime();
  }

  Future<void> _initRuntime() async {
    try {
      NidaaRuntime rt;
      if (widget.runtimeBuilder != null) {
        rt = await widget.runtimeBuilder!();
      } else {
        rt = await NidaaRuntime.createDefault(
          onStateChanged: () {
            if (mounted) unawaited(_refreshDbState());
          },
        );
      }

      if (!mounted) {
        rt.dispose();
        return;
      }

      _serverUrlCtrl.text = rt.gatewaySync.apiBaseUrl;
      setState(() {
        _runtime = rt;
      });
      await _refreshDbState();
      if (widget.runtimeBuilder == null) {
        unawaited(_refreshGps());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _initError = e.toString();
      });
    }
  }

  Future<void> _refreshDbState() async {
    final rt = _runtime;
    if (rt == null) return;
    final token = await rt.db.getOrCreateHouseholdToken();
    final requests = await rt.db.getMyRequests();
    final counters = await rt.db.getFerryCounters();
    if (!mounted) return;
    setState(() {
      _householdToken = token;
      _myRequests = requests;
      _ferryCounters = counters;
    });
  }

  Future<void> _refreshGps() async {
    if (_isLocating) return;
    setState(() => _isLocating = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return;

      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }

      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 6),
          ),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }

      if (pos != null && mounted) {
        final age = DateTime.now().difference(pos.timestamp).inSeconds;
        setState(() {
          _latCtrl.text = pos!.latitude.toStringAsFixed(5);
          _lonCtrl.text = pos.longitude.toStringAsFixed(5);
          _accuracyMeters = pos.accuracy.round();
          _fixAgeSeconds = age < 0 ? 0 : age;
        });
      }
    } catch (_) {
      // Fallback to manual / last-known coordinates when indoors or in tests
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  Future<void> _handleSendSos() async {
    final rt = _runtime;
    if (rt == null) return;

    final lat = double.tryParse(_latCtrl.text.trim()) ?? 0.0;
    final lon = double.tryParse(_lonCtrl.text.trim()) ?? 0.0;
    final note = _noteCtrl.text.trim();
    final truncatedNote = note.length > 60 ? note.substring(0, 60) : note;

    await sendSos(
      meshDb: rt.db,
      nidaaCrypto: rt.crypto,
      gatewaySync: rt.gatewaySync,
      category: _category,
      severity: _severity,
      peopleCount: _peopleCount,
      condition: _condition,
      note: truncatedNote,
      lat: lat,
      lon: lon,
      accuracyMeters: _accuracyMeters,
      fixAgeSeconds: _fixAgeSeconds,
    );

    await _refreshDbState();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('SOS sealed & saved locally (internet checked, ready for P2P)'),
      ),
    );
  }

  Future<void> _handleGatewaySync() async {
    final rt = _runtime;
    if (rt == null || _isSyncing) return;

    setState(() {
      _isSyncing = true;
      _gatewaySummary = 'Syncing with FastAPI...';
    });

    try {
      final result = await rt.gatewaySync.syncWithServer();
      await _refreshDbState();
      if (!mounted) return;
      setState(() {
        _gatewaySummary =
            'Uploaded ${result.uploaded} • Downloaded ${result.newReceipts} receipts';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gatewaySummary = 'Sync error: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isSyncing = false);
      }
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

  @override
  Widget build(BuildContext context) {
    final rt = _runtime;
    if (_initError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Nidaa (نداء) Mesh')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Initialization error:\n$_initError'),
          ),
        ),
      );
    }

    if (rt == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return ListenableBuilder(
      listenable: rt.p2p,
      builder: (context, _) {
        return DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Nidaa (نداء) Mesh'),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: DropdownButton<DemoRole>(
                    value: rt.p2p.role,
                    underline: const SizedBox.shrink(),
                    onChanged: (role) {
                      if (role != null) unawaited(rt.p2p.setRole(role));
                    },
                    items: const [
                      DropdownMenuItem(
                        value: DemoRole.free,
                        child: Text('Free Mode'),
                      ),
                      DropdownMenuItem(
                        value: DemoRole.phoneA,
                        child: Text('Phone A (Victim)'),
                      ),
                      DropdownMenuItem(
                        value: DemoRole.phoneB,
                        child: Text('Phone B (Ferry)'),
                      ),
                      DropdownMenuItem(
                        value: DemoRole.phoneC,
                        child: Text('Phone C (Gateway)'),
                      ),
                    ],
                  ),
                ),
              ],
              bottom: const TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.sos), text: 'Send SOS'),
                  Tab(icon: Icon(Icons.qr_code_2), text: 'My SOS & QR'),
                  Tab(icon: Icon(Icons.hub_outlined), text: 'Ferry & Gateway'),
                ],
              ),
            ),
            body: Column(
              children: [
                _FerryStatusBanner(
                  relayedSos: _ferryCounters.relayedSos,
                  receipts: _ferryCounters.receipts,
                  myCount: _myRequests.length,
                  p2pStatus: rt.p2p.statusMessage,
                  gatewaySummary: _gatewaySummary,
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _buildSosTab(),
                      _buildMyRequestsTab(),
                      _buildFerryGatewayTab(rt),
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

  Widget _buildSosTab() {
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
            DropdownMenuItem(value: 'MED', child: Text('MED — Medical')),
            DropdownMenuItem(value: 'WAT', child: Text('WAT — Water')),
            DropdownMenuItem(value: 'FOD', child: Text('FOD — Food')),
            DropdownMenuItem(value: 'SHL', child: Text('SHL — Shelter')),
          ],
          onChanged: (v) => setState(() => _category = v ?? 'MED'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _severity,
                decoration: const InputDecoration(
                  labelText: 'Severity (Priority)',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 3, child: Text('3 - Life-threatening (P1)')),
                  DropdownMenuItem(value: 2, child: Text('2 - Serious (P2)')),
                  DropdownMenuItem(value: 1, child: Text('1 - Low (P3)')),
                ],
                onChanged: (v) => setState(() => _severity = v ?? 3),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 110,
              child: DropdownButtonFormField<int>(
                initialValue: _peopleCount,
                decoration: const InputDecoration(
                  labelText: 'People',
                  border: OutlineInputBorder(),
                ),
                items: List.generate(
                  50,
                  (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1}')),
                ),
                onChanged: (v) => setState(() => _peopleCount = v ?? 1),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _condition,
          decoration: const InputDecoration(
            labelText: 'Condition',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'NONE', child: Text('NONE')),
            DropdownMenuItem(value: 'INJURED', child: Text('INJURED')),
            DropdownMenuItem(value: 'ILL', child: Text('ILL')),
            DropdownMenuItem(value: 'TRAPPED', child: Text('TRAPPED')),
          ],
          onChanged: (v) => setState(() => _condition = v ?? 'NONE'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _noteCtrl,
          maxLength: 60,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Short Note (encrypted, max 60 chars)',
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
            const SizedBox(width: 8),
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
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Refresh GPS',
              onPressed: _isLocating ? null : _refreshGps,
              icon: _isLocating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'GPS accuracy: ${_accuracyMeters}m • Fix age: ${_fixAgeSeconds}s',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _handleSendSos,
          icon: const Icon(Icons.sos),
          label: const Text('Send SOS (Internet First → Offline P2P)'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
          ),
        ),
      ],
    );
  }

  Widget _buildMyRequestsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                const Text(
                  'Household Token QR (Zero PII)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                if (_householdToken.isNotEmpty)
                  QrImageView(
                    data: _householdToken,
                    version: QrVersions.auto,
                    size: 160,
                    backgroundColor: Colors.white,
                  ),
                const SizedBox(height: 8),
                SelectableText(
                  _householdToken,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'My Sent SOS Requests (${_myRequests.length})',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        if (_myRequests.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No SOS sent from this phone yet.'),
            ),
          )
        else
          ..._myRequests.map((row) {
            final status = row['my_status'] as String? ?? 'QUEUED';
            final id = row['id'] as String? ?? '';
            final shortId = id.length > 8 ? id.substring(0, 8) : id;
            final label = switch (status) {
              'RECEIVED' => 'RECEIVED — وصل للسيرفر',
              'ASSIGNED' => 'ASSIGNED — تم الاستلام — الفريق في الطريق',
              'DELIVERED' => 'DELIVERED — تم التسليم',
              _ => 'QUEUED — في انتظار الإرسال',
            };
            return Card(
              child: ListTile(
                leading: CircleAvatar(
                  child: Text('P${row['p']}'),
                ),
                title: Text('SOS $shortId… • $status'),
                subtitle: Text('$label\nHops: ${row['h']}'),
                isThreeLine: true,
              ),
            );
          }),
      ],
    );
  }

  Widget _buildFerryGatewayTab(NidaaRuntime rt) {
    final p2p = rt.p2p;
    final isHostRole = p2p.role == DemoRole.phoneB;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: ListTile(
            leading: const Icon(Icons.local_shipping_outlined),
            title: Text(
              'Carrying ${_ferryCounters.relayedSos} sealed SOS • ${_ferryCounters.receipts} receipts',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text('Role: ${p2p.role.name} • ${p2p.statusMessage}'),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'P2P Transport',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                SegmentedButton<P2pTransportMode>(
                  segments: const [
                    ButtonSegment(
                      value: P2pTransportMode.wifiDirect,
                      icon: Icon(Icons.wifi_tethering),
                      label: Text('Wi-Fi Direct'),
                    ),
                    ButtonSegment(
                      value: P2pTransportMode.bluetooth,
                      icon: Icon(Icons.bluetooth),
                      label: Text('Bluetooth'),
                    ),
                  ],
                  selected: {p2p.transportMode},
                  onSelectionChanged: (selection) {
                    unawaited(p2p.setTransportMode(selection.first));
                  },
                ),
                const SizedBox(height: 12),
                if (p2p.transportMode == P2pTransportMode.bluetooth) ...[
                  FilledButton.icon(
                    onPressed: p2p.isScanning ? p2p.stopScan : p2p.startScan,
                    icon: Icon(
                      p2p.isScanning ? Icons.bluetooth_connected : Icons.bluetooth,
                    ),
                    label: Text(
                      p2p.isScanning
                          ? 'Stop Bluetooth Mesh (${p2p.connectedClientCount} peers)'
                          : 'Start Bluetooth Mesh',
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (p2p.discoveredPeers.isEmpty)
                    const Text(
                      'No Bluetooth peers connected yet. Ensure Bluetooth & Location are ON.',
                    )
                  else
                    ...p2p.discoveredPeers.map(
                      (peer) => ListTile(
                        dense: true,
                        leading: const Icon(Icons.bluetooth_connected, color: Colors.blue),
                        title: Text(peer.name),
                        subtitle: Text('RFCOMM link (${peer.address})'),
                      ),
                    ),
                ] else ...[
                  Text(
                    isHostRole
                        ? 'Phone B (Ferry Host — Wi-Fi Direct Group)'
                        : 'Wi-Fi Direct / BLE Peer Discovery',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  if (isHostRole)
                    FilledButton.icon(
                      onPressed: p2p.isHosting ? p2p.stopHost : p2p.startHost,
                      icon: Icon(p2p.isHosting ? Icons.stop : Icons.wifi_tethering),
                      label: Text(
                        p2p.isHosting
                            ? 'Stop Ferry Group (${p2p.connectedClientCount} clients)'
                            : 'Start Ferry Group (Phone B)',
                      ),
                    )
                  else ...[
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: p2p.isScanning ? p2p.stopScan : p2p.startScan,
                            icon: Icon(
                              p2p.isScanning ? Icons.stop : Icons.search,
                            ),
                            label: Text(
                              p2p.isScanning ? 'Stop Scan' : 'Scan for Ferry',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (p2p.isConnectedToHost)
                          OutlinedButton.icon(
                            onPressed: p2p.disconnectClient,
                            icon: const Icon(Icons.link_off),
                            label: const Text('Disconnect'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (p2p.discoveredPeers.isEmpty)
                      const Text('No peers found yet. Ensure Location Services are ON.')
                    else
                      ...p2p.discoveredPeers.map(
                        (peer) => ListTile(
                          dense: true,
                          title: Text(peer.name),
                          subtitle: Text(peer.address),
                          trailing: ElevatedButton(
                            onPressed: () => p2p.connectPeer(peer),
                            child: const Text('Connect'),
                          ),
                        ),
                      ),
                  ],
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Gateway Upload (FastAPI /api/v1/mesh/sync)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _serverUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'FastAPI Base URL (laptop hotspot IP)',
                    hintText: 'http://192.168.1.42:8000',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) {
                    rt.gatewaySync.apiBaseUrl = v.trim();
                    unawaited(rt.db.setApiBaseUrl(v));
                  },
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _isSyncing ? null : _handleGatewaySync,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: Text(
                    _isSyncing ? 'Syncing…' : 'مزامنة الآن / Sync Now',
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _gatewaySummary,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (p2p.logs.isNotEmpty) ...[
          Text('P2P Log', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          ...p2p.logs.map(
            (line) => Text(
              line,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ],
      ],
    );
  }
}

class _FerryStatusBanner extends StatelessWidget {
  final int relayedSos;
  final int receipts;
  final int myCount;
  final String p2pStatus;
  final String gatewaySummary;

  const _FerryStatusBanner({
    required this.relayedSos,
    required this.receipts,
    required this.myCount,
    required this.p2pStatus,
    required this.gatewaySummary,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Carrying $relayedSos sealed SOS • $receipts receipts • My SOS: $myCount',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            'P2P: $p2pStatus | Gateway: $gatewaySummary',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
