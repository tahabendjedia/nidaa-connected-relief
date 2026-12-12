import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'mesh_sync_engine.dart';
import 'p2p_controller.dart';

/// Bluetooth P2P transport backed by native Android `BluetoothP2pManager`
/// (BLE discovery + Insecure RFCOMM sockets) over `MethodChannel`/`EventChannel`.
class BluetoothP2pController extends P2pTransportController {
  static const MethodChannel _defaultMethod = MethodChannel('nidaa/p2p');
  static const EventChannel _defaultEvent = EventChannel('nidaa/p2p_events');

  /// While phones are linked, swap inventories this often. Each side answers
  /// with what the other lacks, so anything that arrived after the link opened
  /// (an SOS from a third phone, a receipt from the platform) still moves.
  static const Duration inventoryEvery = Duration(seconds: 15);

  final MethodChannel _method;
  final EventChannel _event;

  DemoRole _role = DemoRole.free;
  MeshSyncEngine? _engine;
  StreamSubscription<dynamic>? _sub;
  Timer? _inventoryTimer;
  Future<void> _frameQueue = Future.value();

  bool _isRunning = false;
  bool _needsLocation = true;
  bool _enablePromptShown = false;
  String _statusMessage = 'Bluetooth idle';
  final Map<String, String> _connectedPeers = {};
  final List<String> _logs = [];

  BluetoothP2pController({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _method = methodChannel ?? _defaultMethod,
        _event = eventChannel ?? _defaultEvent;

  @override
  DemoRole get role => _role;
  @override
  bool get isHosting => _isRunning;
  @override
  bool get isScanning => _isRunning;
  @override
  bool get isConnectedToHost => _connectedPeers.isNotEmpty;
  @override
  int get connectedClientCount => _connectedPeers.length;
  @override
  String get statusMessage => _statusMessage;
  @override
  List<DiscoveredPeer> get discoveredPeers => _connectedPeers.entries
      .map((e) => DiscoveredPeer(name: e.value, address: e.key))
      .toList(growable: false);
  @override
  List<String> get logs => List.unmodifiable(_logs);

  bool get isRunning => _isRunning;

  /// False on Android 12+: the mesh scans with the Location switch off.
  bool get needsLocation => _needsLocation;

  String get _roleLabel => switch (_role) {
        DemoRole.phoneA => 'NIDAA_A',
        DemoRole.phoneB => 'NIDAA_B',
        DemoRole.phoneC => 'NIDAA_C',
        DemoRole.free => 'NIDAA',
      };

  @override
  void attachEngine(MeshSyncEngine engine) {
    _engine = engine;
    _engine?.demoRole = _role;
  }

  void _ensureEventListening() {
    _sub ??= _event.receiveBroadcastStream().listen(
      _handleNativeEvent,
      onError: (Object err) {
        _statusMessage = 'Bluetooth error: $err';
        _addLog(_statusMessage);
        notifyListeners();
      },
    );
  }

  Future<void> _handleNativeEvent(dynamic raw) async {
    if (raw is! Map) return;
    final type = raw['type'] as String?;
    switch (type) {
      case 'peer_connected':
        final peerId = raw['peerId'] as String? ?? '';
        final peerName = raw['peerName'] as String? ?? peerId;
        if (peerId.isEmpty) return;

        if (_engine != null && !_engine!.allowPeerName(peerName)) {
          _addLog('Skipped $peerName (blocked by ${role.name} route lock)');
          await _method.invokeMethod<void>('disconnectPeer', {'peerId': peerId});
          return;
        }

        _connectedPeers[peerId] = peerName;
        _statusMessage = 'Bluetooth connected: $peerName';
        _addLog(_statusMessage);
        _syncInventoryTimer();
        notifyListeners();

        await Future.delayed(const Duration(milliseconds: 300));
        if (_connectedPeers.containsKey(peerId)) {
          await _engine?.sendInventory();
        }

      case 'peer_disconnected':
        final peerId = raw['peerId'] as String? ?? '';
        final removed = _connectedPeers.remove(peerId);
        if (removed != null) {
          _statusMessage = _connectedPeers.isEmpty
              ? (_isRunning ? 'Bluetooth scanning ($_roleLabel)...' : 'Bluetooth idle')
              : 'Bluetooth peers: ${_connectedPeers.length}';
          _addLog('Peer disconnected: $removed');
          _syncInventoryTimer();
          notifyListeners();
        }

      case 'frame':
        final peerId = raw['peerId'] as String? ?? '';
        final b64 = raw['data'] as String?;
        if (!_connectedPeers.containsKey(peerId) || b64 == null) return;
        // One frame at a time, in arrival order: handled in parallel, two
        // copies of one SOS from two neighbours could both pass the
        // "already held?" check and both be forwarded.
        final next = _frameQueue.then((_) async {
          try {
            final jsonText = utf8.decode(base64Decode(b64));
            await _engine?.handleIncomingText(jsonText);
          } catch (e) {
            _addLog('Invalid Bluetooth frame: $e');
          }
        });
        _frameQueue = next;
        await next;

      case 'state':
        final running = raw['isRunning'] as bool? ?? false;
        final msg = raw['message'] as String? ?? '';
        _isRunning = running;
        if (!running && _connectedPeers.isNotEmpty) {
          // Native closed every link (Bluetooth turned off or stopped).
          _connectedPeers.clear();
          _syncInventoryTimer();
        }
        if (msg.isNotEmpty) _statusMessage = msg;
        notifyListeners();

      case 'log':
        _addLog(raw['message'] as String? ?? '');
        notifyListeners();

      case 'error':
        final msg = raw['message'] as String? ?? 'Unknown Bluetooth error';
        _statusMessage = msg;
        _addLog('Bluetooth error: $msg');
        notifyListeners();
    }
  }

  /// For testing native event payloads directly without platform channels.
  Future<void> debugHandleNativeEvent(Map<String, dynamic> event) =>
      _handleNativeEvent(event);

  @override
  Future<void> setRole(DemoRole role) async {
    if (_role == role) return;
    _role = role;
    _engine?.demoRole = role;
    if (_isRunning) {
      await _method.invokeMethod<void>('setLocalLabel', {'label': _roleLabel});
    }
    _statusMessage = 'Role set to ${role.name} ($_roleLabel)';
    _addLog(_statusMessage);
    notifyListeners();
  }

  /// Starts the mesh. If Bluetooth is off, shows Android's one-tap
  /// "turn on Bluetooth?" dialog once per app launch, or again when
  /// [askToEnable] is set (the user tapped the status line).
  Future<bool> startBluetooth({bool askToEnable = false}) async {
    _ensureEventListening();
    final granted = await _method.invokeMethod<bool>('requestPermissions') ?? false;
    if (!granted) {
      _statusMessage = 'Bluetooth/Location permissions denied';
      _addLog(_statusMessage);
      notifyListeners();
      return false;
    }
    try {
      _needsLocation = await _method.invokeMethod<bool>('needsLocation') ?? true;
      final enabled = await _method.invokeMethod<bool>('isBluetoothEnabled') ?? true;
      if (!enabled && (askToEnable || !_enablePromptShown)) {
        _enablePromptShown = true;
        // Once Bluetooth is on, native starts the mesh by itself.
        await _method.invokeMethod<bool>('requestEnableBluetooth');
      }
    } catch (_) {
      // Older native side: carry on, startP2p reports a disabled adapter.
    }

    await _method.invokeMethod<void>('startP2p', {'label': _roleLabel});
    _isRunning = true;
    _statusMessage = 'Bluetooth mesh active ($_roleLabel)';
    _addLog(_statusMessage);
    notifyListeners();
    return true;
  }

  /// Text of Ferry Mode's ongoing notification (FerryService.kt).
  Future<void> updateFerryNotice(String title, String text) async {
    try {
      await _method.invokeMethod<void>('updateFerry', {'title': title, 'text': text});
    } catch (_) {}
  }

  Future<void> stopBluetooth() async {
    try {
      await _method.invokeMethod<void>('stopP2p');
    } catch (_) {}
    _isRunning = false;
    _connectedPeers.clear();
    _syncInventoryTimer();
    _statusMessage = 'Bluetooth stopped';
    _addLog(_statusMessage);
    notifyListeners();
  }

  void _syncInventoryTimer() {
    if (_connectedPeers.isEmpty) {
      _inventoryTimer?.cancel();
      _inventoryTimer = null;
      return;
    }
    _inventoryTimer ??= Timer.periodic(inventoryEvery, (_) {
      if (_connectedPeers.isEmpty) return;
      unawaited(_engine?.sendInventory().catchError((Object _) {}));
    });
  }

  @override
  Future<void> sendText(String jsonText) async {
    if (_connectedPeers.isEmpty) return;
    final b64 = base64Encode(utf8.encode(jsonText));
    final peerIds = _connectedPeers.keys.toList();
    for (final peerId in peerIds) {
      try {
        await _method.invokeMethod<void>('sendFrame', {
          'peerId': peerId,
          'data': b64,
        });
      } catch (e) {
        // One broken link must not stop the frame reaching the others.
        _addLog('Send to $peerId failed: $e');
      }
    }
  }

  @override
  Future<void> startHost() => startBluetooth();

  @override
  Future<void> stopHost() => stopBluetooth();

  @override
  Future<void> startScan() => startBluetooth();

  @override
  Future<void> stopScan() => stopBluetooth();

  @override
  Future<void> connectPeer(DiscoveredPeer peer) async {}

  @override
  Future<void> disconnectClient() => stopBluetooth();

  /// Adds a line to the mesh log (shown in the platform-address dialog).
  void addLog(String message) {
    _addLog(message);
    notifyListeners();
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
    _inventoryTimer?.cancel();
    _inventoryTimer = null;
    unawaited(stopBluetooth());
    unawaited(_sub?.cancel());
    _sub = null;
    super.dispose();
  }
}
