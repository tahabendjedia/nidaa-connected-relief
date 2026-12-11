import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:sodium/sodium.dart';
import '../crypto/nidaa_crypto.dart';
import 'message_store.dart';
import 'p2p_link_cipher.dart';
import 'p2p_transport.dart';

class P2pPeerInfo {
  final String peerId;
  final String? peerName;
  bool linkEncrypted;

  P2pPeerInfo({
    required this.peerId,
    this.peerName,
    this.linkEncrypted = false,
  });
}

/// Orchestrates encrypted Bluetooth P2P discovery, X25519+SecretBox link
/// encryption, and store-and-forward relaying of sealed SOS/AID envelopes and
/// server-signed RCPT receipts.
class P2pMeshService extends ChangeNotifier {
  final Sodium sodium;
  final NidaaCrypto crypto;
  final MessageStore store;
  final P2pTransport transport;

  final Map<String, P2pLinkSession> _sessions = {};
  final Map<String, P2pPeerInfo> _peers = {};
  final List<String> _logs = [];
  StreamSubscription<P2pTransportEvent>? _sub;

  bool _isRunning = false;
  bool _isWifiConnected = false;
  String _statusMessage = 'Idle';

  /// Optional callback invoked when Wi-Fi connectivity becomes available.
  void Function()? onWifiAvailable;

  P2pMeshService({
    required this.sodium,
    required this.crypto,
    required this.store,
    required this.transport,
    this.onWifiAvailable,
  }) {
    _sub = transport.events.listen(_handleTransportEvent);
  }

  bool get isRunning => _isRunning;
  bool get isWifiConnected => _isWifiConnected;
  String get statusMessage => _statusMessage;
  List<P2pPeerInfo> get connectedPeers => List.unmodifiable(_peers.values);
  List<String> get logs => List.unmodifiable(_logs);

  Future<bool> start() async {
    final granted = await transport.requestPermissions();
    if (!granted) {
      _statusMessage = 'Bluetooth/Location permissions denied';
      _addLog(_statusMessage);
      notifyListeners();
      return false;
    }

    await transport.start();
    _isRunning = true;
    _isWifiConnected = await transport.isWifiConnected();
    _statusMessage = 'Bluetooth P2P active';
    _addLog('Bluetooth P2P relay started');
    notifyListeners();

    if (_isWifiConnected) {
      onWifiAvailable?.call();
    }
    return true;
  }

  Future<void> stop() async {
    await transport.stop();
    _isRunning = false;
    _statusMessage = 'Stopped';
    _disposeAllSessions();
    _addLog('Bluetooth P2P relay stopped');
    notifyListeners();
  }

  /// Stores a locally created sealed envelope and relays it immediately to
  /// all encrypted Bluetooth peers.
  Future<void> enqueueLocalEnvelope(Map<String, dynamic> envelope) async {
    final added = await store.upsertEnvelope(envelope, isLocalOrigin: true);
    if (added) {
      final ttl = (envelope['ttl'] as num).toInt();
      _addLog(
        'Queued local packet (${_shortId(envelope["packet_id"])}) p=${envelope["priority"]}',
      );
      if (ttl > 0) {
        final txCopy = Map<String, dynamic>.from(envelope);
        txCopy['hops'] = (envelope['hops'] as num).toInt() + 1;
        txCopy['ttl'] = ttl - 1;
        await _broadcastEncryptedJson({
          't': 'ENV',
          'd': txCopy,
        });
      }
    }
  }

  /// Broadcasts server-verified receipts to connected Bluetooth peers so
  /// offline senders/relays receive delivery confirmation.
  Future<void> broadcastVerifiedReceipts(
    List<Map<String, dynamic>> receipts,
  ) async {
    for (final rcpt in receipts) {
      if (!crypto.verifyReceipt(rcpt)) continue;
      await _broadcastEncryptedJson({
        't': 'RCPT',
        'd': rcpt,
      });
    }
  }

  Future<void> refreshWifiState() async {
    final wifi = await transport.isWifiConnected();
    if (wifi != _isWifiConnected) {
      _isWifiConnected = wifi;
      notifyListeners();
      if (_isWifiConnected) {
        onWifiAvailable?.call();
      }
    }
  }

  Future<void> _handleTransportEvent(P2pTransportEvent event) async {
    switch (event) {
      case PeerConnectedEvent(:final peerId, :final peerName):
        _sessions[peerId]?.dispose();
        final session = P2pLinkSession(sodium);
        _sessions[peerId] = session;
        _peers[peerId] = P2pPeerInfo(peerId: peerId, peerName: peerName);
        _addLog('Peer connected: ${peerName ?? peerId} (starting X25519 handshake)');
        notifyListeners();
        await transport.sendFrame(peerId, session.buildHelloPacket());

      case PeerDisconnectedEvent(:final peerId):
        _sessions.remove(peerId)?.dispose();
        final removed = _peers.remove(peerId);
        if (removed != null) {
          _addLog('Peer disconnected: ${removed.peerName ?? peerId}');
          notifyListeners();
        }

      case FrameReceivedEvent(:final peerId, :final bytes):
        await _onFrameReceived(peerId, bytes);

      case TransportStateEvent(:final isRunning, :final isWifiConnected, :final statusMessage):
        final becameWifi = !_isWifiConnected && isWifiConnected;
        _isRunning = isRunning;
        _isWifiConnected = isWifiConnected;
        _statusMessage = statusMessage;
        notifyListeners();
        if (becameWifi) {
          _addLog('Wi-Fi detected — triggering server sync');
          onWifiAvailable?.call();
        }

      case TransportErrorEvent(:final message):
        _addLog('Transport error: $message');
        notifyListeners();
    }
  }

  Future<void> _onFrameReceived(String peerId, Uint8List bytes) async {
    final session = _sessions[peerId];
    if (session == null) return;

    if (!session.isReady) {
      if (!P2pLinkSession.isHelloPacket(bytes)) {
        _addLog('Dropped non-HELLO frame from $peerId before handshake');
        return;
      }
      try {
        session.completeHandshake(bytes);
        _peers[peerId]?.linkEncrypted = true;
        _addLog('Encrypted link ready with ${_peers[peerId]?.peerName ?? peerId}');
        notifyListeners();

        // Exchange inventory of cached sealed envelopes & verified receipts
        await _sendEncryptedJson(peerId, {
          't': 'INV',
          'envIds': store.pendingEnvelopeIds,
          'rcptIds': store.receiptIds,
        });
      } catch (e) {
        _addLog('Handshake failed with $peerId: $e');
      }
      return;
    }

    try {
      final plainBytes = session.decryptFrame(bytes);
      final packet =
          jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;
      await _handleDecryptedPacket(peerId, packet);
    } catch (e) {
      _addLog('Failed to decrypt/verify frame from $peerId: $e');
    }
  }

  Future<void> _handleDecryptedPacket(
    String peerId,
    Map<String, dynamic> packet,
  ) async {
    final type = packet['t'] as String?;
    switch (type) {
      case 'INV':
        final peerEnvIds =
            (packet['envIds'] as List<dynamic>? ?? []).cast<String>().toSet();
        final peerRcptIds =
            (packet['rcptIds'] as List<dynamic>? ?? []).cast<String>().toSet();

        final receipts = store.receiptsForPeer(peerRcptIds: peerRcptIds);
        for (final rcpt in receipts) {
          await _sendEncryptedJson(peerId, {'t': 'RCPT', 'd': rcpt});
        }

        final envelopes = store.envelopesForPeer(
          peerEnvIds: peerEnvIds,
          peerRcptIds: peerRcptIds,
        );
        for (final env in envelopes) {
          await _sendEncryptedJson(peerId, {'t': 'ENV', 'd': env});
        }

      case 'ENV':
        final rawEnv = packet['d'];
        if (rawEnv is! Map) return;
        final env = Map<String, dynamic>.from(rawEnv);
        final added = await store.upsertEnvelope(env, isLocalOrigin: false);
        if (added) {
          final ttl = (env['ttl'] as num).toInt();
          _addLog(
            'Relayed (${_shortId(env["packet_id"])}) hops=${env["hops"]} ttl=$ttl p=${env["priority"]}',
          );
          if (ttl > 0) {
            final forwardCopy = Map<String, dynamic>.from(env);
            forwardCopy['hops'] = (env['hops'] as num).toInt() + 1;
            forwardCopy['ttl'] = ttl - 1;
            await _broadcastEncryptedJson(
              {'t': 'ENV', 'd': forwardCopy},
              excludePeerId: peerId,
            );
          }
        }

      case 'RCPT':
        final rawRcpt = packet['d'];
        if (rawRcpt is! Map) return;
        final rcpt = Map<String, dynamic>.from(rawRcpt);
        final applied = await store.applyVerifiedReceipt(rcpt, crypto);
        if (applied) {
          final rcptId = rcpt['packet_id'] ?? rcpt['id'];
          _addLog(
            'Verified RCPT (${_shortId(rcptId)}) -> ${rcpt["st"]}',
          );
          await _broadcastEncryptedJson(
            {'t': 'RCPT', 'd': rcpt},
            excludePeerId: peerId,
          );
        }
    }
  }

  Future<void> _broadcastEncryptedJson(
    Map<String, dynamic> payload, {
    String? excludePeerId,
  }) async {
    final targetPeers = _sessions.keys
        .where((id) => id != excludePeerId && (_sessions[id]?.isReady ?? false))
        .toList();
    for (final peerId in targetPeers) {
      await _sendEncryptedJson(peerId, payload);
    }
  }

  Future<void> _sendEncryptedJson(
    String peerId,
    Map<String, dynamic> payload,
  ) async {
    final session = _sessions[peerId];
    if (session == null || !session.isReady) return;
    final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final encrypted = session.encryptFrame(plainBytes);
    await transport.sendFrame(peerId, encrypted);
  }

  void _disposeAllSessions() {
    for (final session in _sessions.values) {
      session.dispose();
    }
    _sessions.clear();
    _peers.clear();
  }

  void _addLog(String message) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    _logs.insert(0, '[$hh:$mm:$ss] $message');
    if (_logs.length > 60) {
      _logs.removeLast();
    }
  }

  static String _shortId(Object? id) {
    final s = id?.toString() ?? '';
    return s.length > 8 ? s.substring(0, 8) : s;
  }

  @override
  void dispose() {
    _sub?.cancel();
    _disposeAllSessions();
    super.dispose();
  }
}
