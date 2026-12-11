import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../crypto/nidaa_crypto.dart';
import '../p2p/message_store.dart';
import '../p2p/p2p_mesh_service.dart';

typedef EnvelopeUploader = Future<List<Map<String, dynamic>>> Function(
  List<Map<String, dynamic>> envelopes,
);

/// Watches for Wi-Fi connectivity and uploads cached Bluetooth P2P envelopes
/// to the FastAPI backend, then verifies returned RCPT signatures and
/// propagates them back into the Bluetooth mesh.
class WifiSyncService extends ChangeNotifier {
  final NidaaCrypto crypto;
  final MessageStore store;
  final P2pMeshService meshService;
  final EnvelopeUploader _uploader;

  String serverBaseUrl;
  bool _isSyncing = false;
  String _lastSyncStatus = 'Waiting for Wi-Fi';
  int _totalSyncedCount = 0;
  Timer? _pollTimer;

  WifiSyncService({
    required this.crypto,
    required this.store,
    required this.meshService,
    this.serverBaseUrl = 'https://api.nidaa.example',
    EnvelopeUploader? customUploader,
  }) : _uploader = customUploader ??
            ((envelopes) => _defaultHttpUpload(serverBaseUrl, envelopes)) {
    meshService.onWifiAvailable = () {
      unawaited(syncNow());
    };
  }

  bool get isSyncing => _isSyncing;
  String get lastSyncStatus => _lastSyncStatus;
  int get totalSyncedCount => _totalSyncedCount;

  /// Starts periodic Wi-Fi polling every [interval] as a safety net alongside
  /// Android ConnectivityManager callbacks.
  void startAutoSync({Duration interval = const Duration(seconds: 20)}) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(interval, (_) async {
      await meshService.refreshWifiState();
      if (meshService.isWifiConnected &&
          store.pendingUploadEnvelopes().isNotEmpty) {
        await syncNow();
      }
    });
  }

  void stopAutoSync() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void updateServerUrl(String url) {
    serverBaseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    notifyListeners();
  }

  Future<int> syncNow({bool requireWifi = true}) async {
    if (_isSyncing) return 0;

    if (requireWifi) {
      await meshService.refreshWifiState();
      if (!meshService.isWifiConnected) {
        _lastSyncStatus = 'Offline (relaying via Bluetooth P2P)';
        notifyListeners();
        return 0;
      }
    }

    final pending = store.pendingUploadEnvelopes();
    if (pending.isEmpty) {
      _lastSyncStatus = 'Wi-Fi connected • Queue empty';
      notifyListeners();
      return 0;
    }

    _isSyncing = true;
    _lastSyncStatus = 'Uploading ${pending.length} sealed envelope(s)...';
    notifyListeners();

    try {
      final rawReceipts = await _uploader(pending);
      final verifiedReceipts = <Map<String, dynamic>>[];

      for (final rcpt in rawReceipts) {
        final ok = await store.applyVerifiedReceipt(rcpt, crypto);
        if (ok) {
          verifiedReceipts.add(rcpt);
        }
      }

      if (verifiedReceipts.isNotEmpty) {
        await meshService.broadcastVerifiedReceipts(verifiedReceipts);
      } else {
        final uploadedIds = pending
            .map((e) => e['packet_id'] as String?)
            .whereType<String>()
            .toList();
        await store.markUploaded(uploadedIds);
      }

      _totalSyncedCount +=
          verifiedReceipts.isNotEmpty ? verifiedReceipts.length : pending.length;
      _lastSyncStatus = verifiedReceipts.isEmpty
          ? 'Synced ${pending.length} packet(s) to /mesh/sync'
          : 'Synced ${verifiedReceipts.length} verified receipt(s)';
      return verifiedReceipts.isNotEmpty
          ? verifiedReceipts.length
          : pending.length;
    } catch (e) {
      _lastSyncStatus = 'Sync error: $e';
      return 0;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  static Future<List<Map<String, dynamic>>> _defaultHttpUpload(
    String baseUrl,
    List<Map<String, dynamic>> envelopes,
  ) async {
    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanBase/mesh/sync');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);

    try {
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({'packets': envelopes}));

      final response = await request.close().timeout(const Duration(seconds: 15));
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'HTTP ${response.statusCode}: $body',
          uri: uri,
        );
      }

      if (body.trim().isEmpty) return const [];
      final decoded = jsonDecode(body);

      if (decoded is Map<String, dynamic>) {
        if (decoded['receipts'] is List) {
          return (decoded['receipts'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        }
        if (decoded['k'] == 'RCPT') {
          return [decoded];
        }
      } else if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  @override
  void dispose() {
    stopAutoSync();
    super.dispose();
  }
}
