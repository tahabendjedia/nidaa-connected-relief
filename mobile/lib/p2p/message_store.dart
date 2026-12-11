import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../crypto/nidaa_crypto.dart';

class CachedEnvelope {
  final Map<String, dynamic> envelope;
  final bool isLocalOrigin;
  final int receivedAtEpoch;
  String status;
  Map<String, dynamic>? receipt;

  CachedEnvelope({
    required this.envelope,
    required this.isLocalOrigin,
    required this.receivedAtEpoch,
    this.status = 'PENDING_P2P',
    this.receipt,
  });

  String get packetId => envelope['packet_id'] as String;
  int get priority => (envelope['priority'] as num).toInt();
  int get ttl => (envelope['ttl'] as num).toInt();
  int get hops => (envelope['hops'] as num).toInt();
  int get createdAt => (envelope['created_at'] as num).toInt();
  bool get isSynced => receipt != null || status == 'SYNCED';

  Map<String, dynamic> toJson() => {
        'envelope': envelope,
        'isLocalOrigin': isLocalOrigin,
        'receivedAtEpoch': receivedAtEpoch,
        'status': status,
        if (receipt != null) 'receipt': receipt,
      };

  factory CachedEnvelope.fromJson(Map<String, dynamic> json) {
    return CachedEnvelope(
      envelope: Map<String, dynamic>.from(json['envelope'] as Map),
      isLocalOrigin: json['isLocalOrigin'] as bool? ?? false,
      receivedAtEpoch: (json['receivedAtEpoch'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'PENDING_P2P',
      receipt: json['receipt'] != null
          ? Map<String, dynamic>.from(json['receipt'] as Map)
          : null,
    );
  }
}

/// Delay-tolerant store-and-forward cache for blind-relay SOS/AID envelopes
/// and optional server-signed RCPT acknowledgements.
class MessageStore extends ChangeNotifier {
  static const int maxAgeSeconds = 48 * 3600;

  final File? storageFile;
  final int Function() nowEpochSeconds;

  final Map<String, CachedEnvelope> _envelopes = {};
  final Map<String, Map<String, dynamic>> _receipts = {};

  MessageStore({
    this.storageFile,
    int Function()? nowEpochSeconds,
  }) : nowEpochSeconds = nowEpochSeconds ??
            (() => DateTime.now().millisecondsSinceEpoch ~/ 1000);

  List<CachedEnvelope> get allEnvelopes {
    pruneExpired();
    final list = _envelopes.values.toList()
      ..sort((a, b) {
        final pCmp = a.priority.compareTo(b.priority);
        if (pCmp != 0) return pCmp;
        return a.createdAt.compareTo(b.createdAt);
      });
    return List.unmodifiable(list);
  }

  List<Map<String, dynamic>> get allReceipts =>
      List.unmodifiable(_receipts.values);

  List<String> get pendingEnvelopeIds {
    pruneExpired();
    return _envelopes.values
        .where((e) => !e.isSynced)
        .map((e) => e.packetId)
        .toList();
  }

  List<String> get receiptIds => _receipts.keys.toList();

  /// Envelopes waiting to be uploaded to FastAPI `/mesh/sync` when Wi-Fi
  /// arrives, ordered by priority ASC (1 = CRITICAL_SOS first).
  List<Map<String, dynamic>> pendingUploadEnvelopes() {
    pruneExpired();
    final pending = _envelopes.values.where((e) => !e.isSynced).toList()
      ..sort((a, b) {
        final pCmp = a.priority.compareTo(b.priority);
        if (pCmp != 0) return pCmp;
        return a.createdAt.compareTo(b.createdAt);
      });
    return pending.map((e) => Map<String, dynamic>.from(e.envelope)).toList();
  }

  /// Envelopes to relay over Bluetooth P2P to a peer that has `peerEnvIds`
  /// and `peerRcptIds`. Drops `ttl <= 0`, increments `hops` by 1, and
  /// decrements `ttl` by 1 in the transmitted copies.
  List<Map<String, dynamic>> envelopesForPeer({
    required Set<String> peerEnvIds,
    required Set<String> peerRcptIds,
  }) {
    pruneExpired();
    final pending = _envelopes.values.where((e) {
      if (e.isSynced) return false;
      if (peerEnvIds.contains(e.packetId) || peerRcptIds.contains(e.packetId)) {
        return false;
      }
      if (e.ttl <= 0) return false;
      return true;
    }).toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));

    return pending.map((e) {
      final copy = Map<String, dynamic>.from(e.envelope);
      copy['hops'] = e.hops + 1;
      copy['ttl'] = e.ttl - 1;
      return copy;
    }).toList();
  }

  List<Map<String, dynamic>> receiptsForPeer({
    required Set<String> peerRcptIds,
  }) {
    return _receipts.entries
        .where((entry) => !peerRcptIds.contains(entry.key))
        .map((entry) => Map<String, dynamic>.from(entry.value))
        .toList();
  }

  /// Inserts a sealed envelope if valid, not expired by age, `ttl > 0`
  /// (unless local origin), and not already cached or receipted.
  Future<bool> upsertEnvelope(
    Map<String, dynamic> rawEnvelope, {
    required bool isLocalOrigin,
  }) async {
    if (!_isValidEnvelope(rawEnvelope)) return false;

    final id = rawEnvelope['packet_id'] as String;
    final ttl = (rawEnvelope['ttl'] as num).toInt();
    final createdAt = (rawEnvelope['created_at'] as num).toInt();
    final now = nowEpochSeconds();

    // Allow ttl == 0 on the receiving hop (can still be uploaded via Wi-Fi),
    // while preventing further Bluetooth relaying (envelopesForPeer checks ttl > 0).
    if (ttl < 0) return false;
    if (now - createdAt > maxAgeSeconds) return false;

    if (_receipts.containsKey(id)) {
      if (isLocalOrigin && !_envelopes.containsKey(id)) {
        final rcpt = _receipts[id]!;
        _envelopes[id] = CachedEnvelope(
          envelope: Map<String, dynamic>.from(rawEnvelope),
          isLocalOrigin: true,
          receivedAtEpoch: now,
          status: rcpt['st'] as String,
          receipt: rcpt,
        );
        await _persist();
        notifyListeners();
      }
      return false;
    }

    if (_envelopes.containsKey(id)) return false;

    _envelopes[id] = CachedEnvelope(
      envelope: Map<String, dynamic>.from(rawEnvelope),
      isLocalOrigin: isLocalOrigin,
      receivedAtEpoch: now,
    );
    await _persist();
    notifyListeners();
    return true;
  }

  /// Marks packets as uploaded when `/mesh/sync` succeeds without returning
  /// signed RCPTs (MVP mode).
  Future<void> markUploaded(List<String> packetIds) async {
    var changed = false;
    for (final id in packetIds) {
      final cached = _envelopes[id];
      if (cached == null) continue;
      if (cached.isLocalOrigin) {
        if (cached.status == 'PENDING_P2P') {
          cached.status = 'SYNCED';
          changed = true;
        }
      } else {
        _envelopes.remove(id);
        changed = true;
      }
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  /// Verifies a server-signed RCPT using [NidaaCrypto.verifyReceipt].
  /// Updates status for local-origin SOS messages and deletes relay-only
  /// cached SOS copies once confirmed by the server.
  Future<bool> applyVerifiedReceipt(
    Map<String, dynamic> rawReceipt,
    NidaaCrypto crypto,
  ) async {
    if (rawReceipt['k'] != 'RCPT') return false;
    final rawId = rawReceipt['packet_id'] ?? rawReceipt['id'];
    if (rawId is! String ||
        rawReceipt['st'] is! String ||
        rawReceipt['ts'] is! num ||
        rawReceipt['sig'] is! String) {
      return false;
    }

    if (!crypto.verifyReceipt(rawReceipt)) {
      return false;
    }

    final newTs = (rawReceipt['ts'] as num).toInt();
    final existing = _receipts[rawId];
    if (existing != null && (existing['ts'] as num).toInt() >= newTs) {
      return false;
    }

    final receiptCopy = Map<String, dynamic>.from(rawReceipt);
    _receipts[rawId] = receiptCopy;

    final cached = _envelopes[rawId];
    if (cached != null) {
      if (cached.isLocalOrigin) {
        cached.status = receiptCopy['st'] as String;
        cached.receipt = receiptCopy;
      } else {
        _envelopes.remove(rawId);
      }
    }

    await _persist();
    notifyListeners();
    return true;
  }

  int pruneExpired() {
    final now = nowEpochSeconds();
    final toRemove = <String>[];
    _envelopes.forEach((id, item) {
      if (!item.isLocalOrigin && (now - item.createdAt > maxAgeSeconds)) {
        toRemove.add(id);
      }
    });
    for (final id in toRemove) {
      _envelopes.remove(id);
    }
    if (toRemove.isNotEmpty) {
      notifyListeners();
    }
    return toRemove.length;
  }

  Future<void> load() async {
    final file = storageFile;
    if (file == null || !await file.exists()) return;
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _envelopes.clear();
      _receipts.clear();

      final envList = decoded['envelopes'] as List<dynamic>? ?? [];
      for (final item in envList) {
        final cached = CachedEnvelope.fromJson(
          Map<String, dynamic>.from(item as Map),
        );
        if (_isValidEnvelope(cached.envelope)) {
          _envelopes[cached.packetId] = cached;
        }
      }

      final rcptList = decoded['receipts'] as List<dynamic>? ?? [];
      for (final item in rcptList) {
        final r = Map<String, dynamic>.from(item as Map);
        final id = (r['packet_id'] ?? r['id']) as String?;
        if (id != null) {
          _receipts[id] = r;
        }
      }
      pruneExpired();
      notifyListeners();
    } catch (_) {
      // Ignore corrupt cache file and start clean
    }
  }

  Future<void> _persist() async {
    final file = storageFile;
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      final payload = jsonEncode({
        'envelopes': _envelopes.values.map((e) => e.toJson()).toList(),
        'receipts': _receipts.values.toList(),
      });
      await file.writeAsString(payload, flush: true);
    } catch (_) {
      // Non-fatal persistence failure
    }
  }

  static bool _isValidEnvelope(Map<String, dynamic> env) {
    return env['packet_id'] is String &&
        (env['packet_id'] as String).isNotEmpty &&
        env['priority'] is num &&
        env['ttl'] is num &&
        env['hops'] is num &&
        env['created_at'] is num &&
        env['sealed_payload'] is String &&
        (env['sealed_payload'] as String).isNotEmpty;
  }
}
