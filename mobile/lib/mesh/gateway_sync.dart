import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;
import '../crypto/nidaa_crypto.dart';
import '../data/mesh_db.dart';

class GatewaySync {
  static const String defaultApiBaseUrl = 'http://192.168.1.42:8000';

  final MeshDb db;
  final NidaaCrypto crypto;
  final Future<void> Function()? leaveP2pGroupBeforeUpload;

  /// Called for each receipt from the platform that this phone did not hold,
  /// so it can be passed to the phones already linked.
  Future<void> Function(Map<String, dynamic> receipt)? onNewReceipt;

  /// Diagnostic lines (rejections, receipts that fail the signature check).
  void Function(String line)? onLog;
  final http.Client _httpClient;
  final Future<bool> Function()? _connectivityChecker;

  String apiBaseUrl;

  GatewaySync({
    required this.db,
    required this.crypto,
    this.apiBaseUrl = defaultApiBaseUrl,
    this.leaveP2pGroupBeforeUpload,
    this.onNewReceipt,
    this.onLog,
    http.Client? httpClient,
    Future<bool> Function()? connectivityChecker,
  })  : _httpClient = httpClient ?? http.Client(),
        _connectivityChecker = connectivityChecker;

  Future<bool> hasInternet() async {
    if (_connectivityChecker != null) {
      return _connectivityChecker();
    }
    final results = await Connectivity().checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  }

  /// Resolves `<base>/api/v1/mesh/sync` whether [apiBaseUrl] includes `/api/v1` or not.
  Uri buildSyncUri() {
    final clean = apiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.endsWith('/api/v1')) {
      return Uri.parse('$clean/mesh/sync');
    }
    return Uri.parse('$clean/api/v1/mesh/sync');
  }

  /// Uploads queued sealed envelopes and pulls newly signed receipts from FastAPI.
  /// Returns counts so Phone C can show "Uploaded X • Downloaded Y receipts".
  Future<({int uploaded, int newReceipts})> syncWithServer() async {
    if (!await hasInternet()) return (uploaded: 0, newReceipts: 0);

    // Critical Android fix: disconnect local Wi-Fi Direct group before HTTP upload
    if (leaveP2pGroupBeforeUpload != null) {
      await leaveP2pGroupBeforeUpload!();
      await Future.delayed(const Duration(milliseconds: 500));
    }

    final envelopes = await db.getActiveEnvelopesForWire();
    final since = await db.getLastSyncTs();

    final resp = await _httpClient
        .post(
          buildSyncUri(),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'envelopes': envelopes, 'since': since}),
        )
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode != 200) {
      throw Exception('Sync failed (${resp.statusCode}): ${resp.body}');
    }

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final accepted = (data['accepted_ids'] as List?)?.length ?? 0;
    final rejected = (data['rejected'] as List?) ?? const [];
    final receipts = (data['receipts'] as List?) ?? const [];

    for (final item in rejected) {
      if (item is Map && item['id'] is String) {
        final id = item['id'] as String;
        onLog?.call('rejected ${id.length > 8 ? id.substring(0, 8) : id}: ${item['reason']}');
        await db.deleteRejectedEnvelope(id);
      }
    }

    int verifiedCount = 0;
    int maxTs = since;
    for (final raw in receipts) {
      final r = Map<String, dynamic>.from(raw as Map);
      if (crypto.verifyReceipt(r)) {
        // auto-deletes synced relay envelopes on Phone C too
        final isNew = await db.saveVerifiedReceipt(r);
        if (isNew) await onNewReceipt?.call(r);
        verifiedCount++;
        final ts = (r['ts'] as num).toInt();
        if (ts > maxTs) maxTs = ts;
      }
    }
    final unverified = receipts.length - verifiedCount;
    if (unverified > 0) {
      // Usually the app's signing key doesn't match the server's.
      onLog?.call('$unverified receipt(s) failed the signature check');
    }
    if (accepted > 0 || verifiedCount > 0) {
      onLog?.call('uploaded $accepted SOS, $verifiedCount receipt(s) back');
    }

    if (maxTs > since) await db.setLastSyncTs(maxTs);
    return (uploaded: accepted, newReceipts: verifiedCount);
  }
}
