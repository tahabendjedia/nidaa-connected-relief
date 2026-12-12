import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:sodium_libs/sodium_libs.dart';
import 'package:uuid/uuid.dart';

import '../crypto/nidaa_crypto.dart';
import '../data/mesh_db.dart';
import '../mesh/bluetooth_p2p_controller.dart';
import '../mesh/gateway_sync.dart';
import '../mesh/mesh_sync_engine.dart';
import 'sos_service.dart';

/// What the phone-to-phone link is doing, shown on home.
enum MeshLink { starting, bluetoothOff, locationOff, noPermission, searching, connected }

/// The real phone logic behind the screens, built on the team's mesh code:
/// the SOS is sealed for the platform, kept in the local queue, carried phone
/// to phone over Bluetooth (automatic, no buttons), uploaded as soon as the
/// platform answers, and its signed receipts update the status.
class MeshSosService extends SosService {
  MeshSosService._(this._db, this._crypto, this._bluetooth, this._engine, this._gateway);

  final MeshDb _db;
  final NidaaCrypto _crypto;
  final BluetoothP2pController _bluetooth;
  final MeshSyncEngine _engine;
  final GatewaySync _gateway;

  String _token = '';
  bool _onboarded = false;
  bool _online = false;
  RawDatagramSocket? _discovery;
  bool _locationOn = true;
  bool _btListening = false;

  /// Bump to wipe every phone's SOS history once on its next update.
  static const _historyResetVersion = '1';
  bool _syncing = false;
  SentSos? _active;
  int _carrying = 0;
  Timer? _timer;
  StreamSubscription<List<ConnectivityResult>>? _netSub;

  static Future<MeshSosService> create() async {
    final sodium = await SodiumInit.init();
    final db = MeshDb();
    await db.init();
    final crypto = NidaaCrypto(sodium);
    final bluetooth = BluetoothP2pController();
    late final MeshSosService service;
    final engine = MeshSyncEngine(
      db: db,
      crypto: crypto,
      sendWire: bluetooth.sendText,
      onStateChanged: () => service._onMeshChanged(),
    );
    bluetooth.attachEngine(engine);
    final saved = await db.getApiBaseUrl();
    final gateway = GatewaySync(
      db: db,
      crypto: crypto,
      apiBaseUrl: (saved != null && saved.isNotEmpty) ? saved : GatewaySync.defaultApiBaseUrl,
    );
    service = MeshSosService._(db, crypto, bluetooth, engine, gateway);
    await service._load();
    return service;
  }

  Future<void> _load() async {
    _token = await _db.getOrCreateHouseholdToken();
    _onboarded = await _db.getValue('onboarded') == '1';
    // One-time clean start for this release: SOS from earlier test builds are dropped.
    if (await _db.getValue('history_reset') != _historyResetVersion) {
      await _db.clearSosHistory();
      await _db.setValue('history_reset', _historyResetVersion);
    }
    await _refresh();
    if (_onboarded) await _startMesh();
  }

  // ── State the screens read ─────────────────────────────────────────────

  @override
  bool get online => _online;

  @override
  String get householdToken => _token;

  @override
  SentSos? get active => _active;

  @override
  bool get onboarded => _onboarded;

  @override
  bool get canSendSms => false;

  /// Phones connected right now over Bluetooth.
  int get nearbyPhones => _bluetooth.connectedClientCount;

  MeshLink get meshLink {
    final msg = _bluetooth.statusMessage.toLowerCase();
    if (msg.contains('permission')) return MeshLink.noPermission;
    if (msg.contains('disabled') || msg.contains('unavailable') || msg.contains('not supported')) {
      return MeshLink.bluetoothOff;
    }
    if (!_locationOn) return MeshLink.locationOff;
    if (_bluetooth.connectedClientCount > 0) return MeshLink.connected;
    if (_bluetooth.isRunning) return MeshLink.searching;
    return MeshLink.starting;
  }

  /// Try Bluetooth again (after the user turned it on or allowed permissions).
  Future<void> retryBluetooth() async {
    try {
      await _bluetooth.startBluetooth();
    } catch (_) {}
    notifyListeners();
  }

  /// Sealed SOS of other families this phone is carrying.
  int get carryingForOthers => _carrying;

  /// Platform address, for example `http://192.168.1.10:8000`.
  String get serverUrl => _gateway.apiBaseUrl;

  Future<void> setServerUrl(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) return;
    _gateway.apiBaseUrl = clean;
    await _db.setApiBaseUrl(clean);
    unawaited(_tick());
  }

  // ── Actions ────────────────────────────────────────────────────────────

  @override
  Future<void> completeOnboarding() async {
    // Location first (Geolocator), then Bluetooth + nearby devices (native).
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    } catch (_) {}
    await _db.setValue('onboarded', '1');
    _onboarded = true;
    notifyListeners();
    await _startMesh();
  }

  @override
  Future<LocationFix?> currentLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        return null;
      }
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 8),
          ),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }
      if (pos == null) return null;
      _lastFixAge = DateTime.now().difference(pos.timestamp).inSeconds.clamp(0, 1 << 30);
      _lastFix = LocationFix(pos.latitude, pos.longitude, pos.accuracy.round());
      _lastFixAt = DateTime.now();
      return _lastFix;
    } catch (_) {
      return null;
    }
  }

  int _lastFixAge = 0;
  LocationFix? _lastFix;
  DateTime _lastFixAt = DateTime(2000);

  @override
  Future<SentSos> send(SosDraft draft) async {
    // The details screen already asked for a fix a moment ago: reuse it.
    final recent = _lastFix != null && DateTime.now().difference(_lastFixAt).inMinutes < 2;
    final fix = recent ? _lastFix : await currentLocation();
    final (cat, cnd) = _codes(draft.need);
    final note = draft.note.trim();
    // Seal and queue locally first; upload happens in the background, so
    // the family never waits on a slow network.
    final id = const Uuid().v4().replaceAll('-', '');
    final exp = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 172800;
    final severity = draft.need == SosNeed.trapped ? 3 : draft.severity.index + 1;
    final env = _crypto.buildSealedEnvelope(
      messageId: id,
      priority: severity == 3 ? 1 : (severity == 2 ? 2 : 3),
      expiryEpoch: exp,
      category: cat,
      severity: severity,
      lat: fix?.lat ?? 0,
      lon: fix?.lon ?? 0,
      accuracyMeters: fix?.accuracyMeters ?? 0,
      fixAgeSeconds: fix == null ? 0 : _lastFixAge,
      peopleCount: draft.people.clamp(1, 50),
      condition: cnd,
      note: note.length > 60 ? note.substring(0, 60) : note,
      householdToken: _token,
    );
    await _db.saveEnvelope(env, isMine: true);
    await _db.setValue('need:$id', draft.need.name);
    await _refresh();
    // Hand it to any phone already connected.
    unawaited(_engine.sendInventory().catchError((_) {}));
    unawaited(_tick());
    return _active!;
  }

  @override
  Future<void> sendBySms(SentSos sos) async {}

  // Sharing the APK is not built yet (see the share screens).
  @override
  Future<void> shareApkFile() async {}

  @override
  WifiShareInfo get wifiShare => const WifiShareInfo(
        networkName: 'Nidaa-Share',
        password: '—',
        downloadUrl: 'http://192.168.49.1:8080',
      );

  @override
  Future<void> startWifiShare() async {}

  @override
  Future<void> stopWifiShare() async {}

  // ── Mesh, upload and receipts ──────────────────────────────────────────

  Future<void> _startMesh() async {
    if (!_btListening) {
      _btListening = true;
      _bluetooth.addListener(notifyListeners); // link status on home stays live
    }
    try {
      await _bluetooth.startBluetooth();
    } catch (_) {
      // No Bluetooth (emulator, tests): the phone can still upload directly.
    }
    _netSub ??= Connectivity().onConnectivityChanged.listen((_) => _tick());
    _timer ??= Timer.periodic(const Duration(seconds: 10), (_) => _tick());
    unawaited(_listenForPlatform());
    unawaited(_tick());
  }

  /// The platform announces itself on the local Wi-Fi/hotspot every 2 s
  /// (`NIDAA <port>` on UDP 47800, backend/app/discovery.py). While the saved
  /// address doesn't answer, the first announcement heard becomes the address,
  /// so nobody has to type it.
  Future<void> _listenForPlatform() async {
    if (_discovery != null) return;
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 47800, reuseAddress: true);
      socket.broadcastEnabled = true;
      _discovery = socket;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket.receive();
        if (dg == null || _online) return;
        final msg = String.fromCharCodes(dg.data).trim();
        final match = RegExp(r'^NIDAA (\d{2,5})$').firstMatch(msg);
        if (match == null) return;
        final url = 'http://${dg.address.address}:${match.group(1)}';
        if (url != _gateway.apiBaseUrl) unawaited(setServerUrl(url));
      });
    } catch (_) {
      // Port busy or no network: the saved address still works.
    }
  }

  /// Online = the platform answers `/health` within 3 s. If it does, upload
  /// the queue and bring back receipts.
  Future<void> _tick() async {
    if (_syncing) return;
    _syncing = true;
    try {
      final was = _online;
      final wasLocation = _locationOn;
      try {
        _locationOn = await Geolocator.isLocationServiceEnabled();
      } catch (_) {}
      if (wasLocation != _locationOn) notifyListeners();
      _online = await _platformAnswers();
      if (_online) {
        try {
          await _gateway.syncWithServer();
        } catch (_) {}
      }
      await _refresh(force: was != _online);
    } finally {
      _syncing = false;
    }
  }

  Future<bool> _platformAnswers() async {
    try {
      final base = _gateway.apiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final root = base.endsWith('/api/v1') ? base : '$base/api/v1';
      final res = await http.get(Uri.parse('$root/health')).timeout(const Duration(seconds: 3));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  void _onMeshChanged() {
    unawaited(_refresh(force: true));
  }

  /// Rebuilds [active] and the carry counter from the local queue.
  Future<void> _refresh({bool force = false}) async {
    final before = (_active?.id, _active?.status, _carrying);
    final mine = await _db.getMyRequests();
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    SentSos? latest;
    for (final row in mine) {
      final exp = (row['exp'] as num).toInt();
      if (exp < now) continue;
      final id = row['id'] as String;
      final needName = await _db.getValue('need:$id');
      latest = SentSos(
        id: id,
        need: SosNeed.values.firstWhere((n) => n.name == needName, orElse: () => SosNeed.medical),
        createdAt: DateTime.fromMillisecondsSinceEpoch((exp - 172800) * 1000),
        status: _status(row['my_status'] as String),
      );
      break;
    }
    _active = latest;
    _carrying = (await _db.getFerryCounters()).relayedSos;
    if (force || before != (_active?.id, _active?.status, _carrying)) notifyListeners();
  }

  static SosStatus _status(String s) => switch (s) {
        'RECEIVED' => SosStatus.received,
        'ASSIGNED' => SosStatus.assigned,
        'DELIVERED' => SosStatus.delivered,
        _ => SosStatus.saved,
      };

  /// Contract §3: `cat` is MED/WAT/FOD/SHL; "trapped" is a condition.
  static (String, String) _codes(SosNeed need) => switch (need) {
        SosNeed.trapped => ('MED', 'TRAPPED'),
        SosNeed.medical => ('MED', 'INJURED'),
        SosNeed.water => ('WAT', 'NEED_HELP'),
        SosNeed.food => ('FOD', 'NEED_HELP'),
        SosNeed.shelter => ('SHL', 'NEED_HELP'),
      };

  @override
  void dispose() {
    _timer?.cancel();
    _netSub?.cancel();
    _discovery?.close();
    _bluetooth.removeListener(notifyListeners);
    _bluetooth.dispose();
    unawaited(_db.close());
    super.dispose();
  }
}
