import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_p2p_connection/flutter_p2p_connection.dart';
import 'bluetooth_p2p_controller.dart';
import 'mesh_sync_engine.dart';

enum P2pTransportMode { wifiDirect, bluetooth }

class DiscoveredPeer {
  final String name;
  final String address;
  final BleDiscoveredDevice? rawDevice;

  const DiscoveredPeer({
    required this.name,
    required this.address,
    this.rawDevice,
  });
}

/// Transport-agnostic controller interface so `main.dart` works with
/// `FlutterP2pConnectionController` on Android and fakes in widget tests.
abstract class P2pTransportController extends ChangeNotifier {
  P2pTransportMode get transportMode => P2pTransportMode.wifiDirect;
  DemoRole get role;
  bool get isHosting;
  bool get isScanning;
  bool get isConnectedToHost;
  int get connectedClientCount;
  String get statusMessage;
  List<DiscoveredPeer> get discoveredPeers;
  List<String> get logs;

  Future<void> setTransportMode(P2pTransportMode mode) async {}
  Future<void> setRole(DemoRole role);
  Future<void> sendText(String jsonText);
  Future<void> startHost();
  Future<void> stopHost();
  Future<void> startScan();
  Future<void> stopScan();
  Future<void> connectPeer(DiscoveredPeer peer);
  Future<void> disconnectClient();
  void attachEngine(MeshSyncEngine engine);
}

/// Wires `flutter_p2p_connection` (`FlutterP2pHost` for Phone B,
/// `FlutterP2pClient` for Phone A / Phone C / Free) to [MeshSyncEngine].
class FlutterP2pConnectionController extends P2pTransportController {
  DemoRole _role = DemoRole.free;
  MeshSyncEngine? _engine;

  FlutterP2pHost? _host;
  FlutterP2pClient? _client;

  StreamSubscription<String>? _textSub;
  StreamSubscription<HotspotHostState>? _hostStateSub;
  StreamSubscription<List<P2pClientInfo>>? _clientListSub;
  StreamSubscription<HotspotClientState>? _clientStateSub;
  StreamSubscription<List<BleDiscoveredDevice>>? _scanSub;

  bool _isHosting = false;
  bool _isScanning = false;
  bool _isConnectedToHost = false;
  int _connectedClientCount = 0;
  Set<String> _knownHostClientIds = {};
  String _statusMessage = 'Idle';
  List<DiscoveredPeer> _discoveredPeers = const [];
  final List<String> _logs = [];

  @override
  DemoRole get role => _role;
  @override
  bool get isHosting => _isHosting;
  @override
  bool get isScanning => _isScanning;
  @override
  bool get isConnectedToHost => _isConnectedToHost;
  @override
  int get connectedClientCount => _connectedClientCount;
  @override
  String get statusMessage => _statusMessage;
  @override
  List<DiscoveredPeer> get discoveredPeers =>
      List.unmodifiable(_discoveredPeers);
  @override
  List<String> get logs => List.unmodifiable(_logs);

  @override
  void attachEngine(MeshSyncEngine engine) {
    _engine = engine;
    _engine?.demoRole = _role;
  }

  @override
  Future<void> setRole(DemoRole role) async {
    if (_role == role) return;
    await _teardownActiveTransport();
    _role = role;
    _engine?.demoRole = role;
    _statusMessage = 'Role set to ${role.name}';
    _addLog(_statusMessage);
    notifyListeners();
  }

  @override
  Future<void> sendText(String jsonText) async {
    if (_role == DemoRole.phoneB) {
      await _host?.broadcastText(jsonText);
    } else {
      await _client?.broadcastText(jsonText);
    }
  }

  Future<void> _ensurePermissionsAndServices({
    required bool asHost,
  }) async {
    if (asHost) {
      final host = _host!;
      if (!await host.checkP2pPermissions()) {
        await host.askP2pPermissions();
      }
      if (!await host.checkBluetoothPermissions()) {
        await host.askBluetoothPermissions();
      }
      if (!await host.checkWifiEnabled()) {
        await host.enableWifiServices();
      }
      if (!await host.checkLocationEnabled()) {
        await host.enableLocationServices();
      }
    } else {
      final client = _client!;
      if (!await client.checkP2pPermissions()) {
        await client.askP2pPermissions();
      }
      if (!await client.checkBluetoothPermissions()) {
        await client.askBluetoothPermissions();
      }
      if (!await client.checkWifiEnabled()) {
        await client.enableWifiServices();
      }
      if (!await client.checkLocationEnabled()) {
        await client.enableLocationServices();
      }
    }
  }

  @override
  Future<void> startHost() async {
    await _teardownActiveTransport();
    final host = FlutterP2pHost();
    _host = host;

    await host.initialize();
    await _ensurePermissionsAndServices(asHost: true);

    _textSub = host.streamReceivedTexts().listen((txt) {
      _engine?.handleIncomingText(txt);
    });

    _hostStateSub = host.streamHotspotState().listen((state) {
      _isHosting = state.isActive;
      _statusMessage =
          state.isActive ? 'Ferry group active (${state.ssid})' : 'Host inactive';
      notifyListeners();
    });

    _clientListSub = host.streamClientList().listen((clients) async {
      final ids = clients.map((c) => c.id).toSet();
      final hasNewClient = ids.difference(_knownHostClientIds).isNotEmpty;
      _knownHostClientIds = ids;
      _connectedClientCount = clients.length;
      notifyListeners();

      if (hasNewClient) {
        _addLog('Client joined Ferry group (total: ${clients.length})');
        await Future.delayed(const Duration(milliseconds: 300));
        await _engine?.sendInventory();
      }
    });

    final hostState = await host.createGroup(advertise: true);
    _isHosting = hostState.isActive;
    _statusMessage = hostState.isActive
        ? 'Ferry group active (${hostState.ssid})'
        : 'Failed to create Ferry group';
    _addLog(_statusMessage);
    notifyListeners();
  }

  @override
  Future<void> stopHost() async {
    await _teardownActiveTransport();
    _statusMessage = 'Ferry host stopped';
    _addLog(_statusMessage);
    notifyListeners();
  }

  Future<FlutterP2pClient> _ensureClient() async {
    final existing = _client;
    if (existing != null) return existing;

    final client = FlutterP2pClient();
    _client = client;
    await client.initialize();
    await _ensurePermissionsAndServices(asHost: false);

    _textSub = client.streamReceivedTexts().listen((txt) {
      _engine?.handleIncomingText(txt);
    });

    _clientStateSub = client.streamHotspotState().listen((state) async {
      final justConnected = !_isConnectedToHost && state.isActive;
      _isConnectedToHost = state.isActive;
      _statusMessage = state.isActive
          ? 'Connected to ${state.hostSsid}'
          : 'Disconnected from peer';
      notifyListeners();

      if (justConnected) {
        _addLog('Connected to P2P host: ${state.hostSsid}');
        // Step 5A requirement: 300ms delay on Client so Host is listening
        await Future.delayed(const Duration(milliseconds: 300));
        await _engine?.sendInventory();
      }
    });

    return client;
  }

  @override
  Future<void> startScan() async {
    final client = await _ensureClient();
    await _scanSub?.cancel();
    _discoveredPeers = const [];
    _isScanning = true;
    _statusMessage = 'Scanning nearby Nidaa peers...';
    notifyListeners();

    _scanSub = await client.startScan((devices) {
      final engine = _engine;
      final filtered = devices
          .where(
            (d) => engine == null || engine.allowPeerName(d.deviceName),
          )
          .map(
            (d) => DiscoveredPeer(
              name: d.deviceName,
              address: d.deviceAddress,
              rawDevice: d,
            ),
          )
          .toList();
      _discoveredPeers = filtered;
      notifyListeners();
    });
  }

  @override
  Future<void> stopScan() async {
    await _scanSub?.cancel();
    _scanSub = null;
    await _client?.stopScan();
    _isScanning = false;
    _statusMessage = _isConnectedToHost ? _statusMessage : 'Scan stopped';
    notifyListeners();
  }

  @override
  Future<void> connectPeer(DiscoveredPeer peer) async {
    final raw = peer.rawDevice;
    if (raw == null) return;
    await stopScan();
    final client = await _ensureClient();
    _statusMessage = 'Connecting to ${peer.name}...';
    _addLog(_statusMessage);
    notifyListeners();
    await client.connectWithDevice(raw);
  }

  @override
  Future<void> disconnectClient() async {
    if (_client == null) return;
    try {
      await _client!.disconnect();
    } catch (_) {
      // Ignore if not connected
    }
    _isConnectedToHost = false;
    _statusMessage = 'Left P2P group';
    _addLog(_statusMessage);
    notifyListeners();
  }

  Future<void> _teardownActiveTransport() async {
    await _scanSub?.cancel();
    _scanSub = null;
    await _textSub?.cancel();
    _textSub = null;
    await _hostStateSub?.cancel();
    _hostStateSub = null;
    await _clientListSub?.cancel();
    _clientListSub = null;
    await _clientStateSub?.cancel();
    _clientStateSub = null;

    if (_host != null) {
      try {
        await _host!.removeGroup();
      } catch (_) {}
      try {
        await _host!.dispose();
      } catch (_) {}
      _host = null;
    }
    if (_client != null) {
      try {
        await _client!.stopScan();
      } catch (_) {}
      try {
        await _client!.disconnect();
      } catch (_) {}
      try {
        await _client!.dispose();
      } catch (_) {}
      _client = null;
    }

    _isHosting = false;
    _isScanning = false;
    _isConnectedToHost = false;
    _connectedClientCount = 0;
    _knownHostClientIds = {};
    _discoveredPeers = const [];
  }

  void _addLog(String message) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    _logs.insert(0, '[$hh:$mm:$ss] $message');
    if (_logs.length > 50) {
      _logs.removeLast();
    }
  }

  @override
  void dispose() {
    unawaited(_teardownActiveTransport());
    super.dispose();
  }
}

/// Manages both Wi-Fi Direct (`flutter_p2p_connection`) and native Bluetooth
/// (`BluetoothP2pController`) behind a single [P2pTransportController].
class DualP2pController extends P2pTransportController {
  final FlutterP2pConnectionController wifiDirect;
  final BluetoothP2pController bluetooth;

  P2pTransportMode _mode;
  MeshSyncEngine? _engine;

  DualP2pController({
    FlutterP2pConnectionController? wifiDirect,
    BluetoothP2pController? bluetooth,
    P2pTransportMode initialMode = P2pTransportMode.wifiDirect,
  })  : wifiDirect = wifiDirect ?? FlutterP2pConnectionController(),
        bluetooth = bluetooth ?? BluetoothP2pController(),
        _mode = initialMode {
    this.wifiDirect.addListener(notifyListeners);
    this.bluetooth.addListener(notifyListeners);
  }

  P2pTransportController get _active =>
      _mode == P2pTransportMode.wifiDirect ? wifiDirect : bluetooth;

  @override
  P2pTransportMode get transportMode => _mode;
  @override
  DemoRole get role => _active.role;
  @override
  bool get isHosting => _active.isHosting;
  @override
  bool get isScanning => _active.isScanning;
  @override
  bool get isConnectedToHost => _active.isConnectedToHost;
  @override
  int get connectedClientCount => _active.connectedClientCount;
  @override
  String get statusMessage => _active.statusMessage;
  @override
  List<DiscoveredPeer> get discoveredPeers => _active.discoveredPeers;
  @override
  List<String> get logs => _active.logs;

  @override
  void attachEngine(MeshSyncEngine engine) {
    _engine = engine;
    wifiDirect.attachEngine(engine);
    bluetooth.attachEngine(engine);
  }

  @override
  Future<void> setTransportMode(P2pTransportMode mode) async {
    if (_mode == mode) return;
    final currentRole = _active.role;
    if (_mode == P2pTransportMode.wifiDirect) {
      await wifiDirect.stopHost();
    } else {
      await bluetooth.stopBluetooth();
    }
    _mode = mode;
    if (_engine != null) {
      _active.attachEngine(_engine!);
    }
    await _active.setRole(currentRole);
    notifyListeners();
  }

  @override
  Future<void> setRole(DemoRole role) async {
    await wifiDirect.setRole(role);
    await bluetooth.setRole(role);
  }

  @override
  Future<void> sendText(String jsonText) => _active.sendText(jsonText);

  @override
  Future<void> startHost() => _active.startHost();

  @override
  Future<void> stopHost() => _active.stopHost();

  @override
  Future<void> startScan() => _active.startScan();

  @override
  Future<void> stopScan() => _active.stopScan();

  @override
  Future<void> connectPeer(DiscoveredPeer peer) => _active.connectPeer(peer);

  @override
  Future<void> disconnectClient() => _active.disconnectClient();

  /// Only disconnects Wi-Fi Direct before HTTP upload; Bluetooth stays up
  /// because it does not interfere with Wi-Fi / cellular routing.
  Future<void> leaveWifiDirectGroupBeforeUpload() async {
    if (_mode == P2pTransportMode.wifiDirect) {
      await wifiDirect.disconnectClient();
    }
  }

  @override
  void dispose() {
    wifiDirect.removeListener(notifyListeners);
    bluetooth.removeListener(notifyListeners);
    wifiDirect.dispose();
    bluetooth.dispose();
    super.dispose();
  }
}
