import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';

sealed class P2pTransportEvent {
  const P2pTransportEvent();
}

class PeerConnectedEvent extends P2pTransportEvent {
  final String peerId;
  final String? peerName;
  const PeerConnectedEvent(this.peerId, {this.peerName});
}

class PeerDisconnectedEvent extends P2pTransportEvent {
  final String peerId;
  const PeerDisconnectedEvent(this.peerId);
}

class FrameReceivedEvent extends P2pTransportEvent {
  final String peerId;
  final Uint8List bytes;
  const FrameReceivedEvent(this.peerId, this.bytes);
}

class TransportStateEvent extends P2pTransportEvent {
  final bool isRunning;
  final bool isWifiConnected;
  final String statusMessage;
  const TransportStateEvent({
    required this.isRunning,
    required this.isWifiConnected,
    required this.statusMessage,
  });
}

class TransportErrorEvent extends P2pTransportEvent {
  final String message;
  const TransportErrorEvent(this.message);
}

/// Abstract P2P transport (Bluetooth on Android, InMemory in tests).
abstract class P2pTransport {
  Stream<P2pTransportEvent> get events;
  Future<bool> requestPermissions();
  Future<void> start();
  Future<void> stop();
  Future<void> sendFrame(String peerId, Uint8List bytes);
  Future<bool> isWifiConnected();
  Future<void> dispose();
}

/// Native Android Bluetooth P2P transport backed by BLE discovery +
/// Insecure RFCOMM SPP sockets via MethodChannel / EventChannel.
class AndroidBluetoothP2pTransport implements P2pTransport {
  static const MethodChannel _method = MethodChannel('nidaa/p2p');
  static const EventChannel _event = EventChannel('nidaa/p2p_events');

  final StreamController<P2pTransportEvent> _controller =
      StreamController<P2pTransportEvent>.broadcast();
  StreamSubscription<dynamic>? _sub;

  AndroidBluetoothP2pTransport() {
    _sub = _event.receiveBroadcastStream().listen(
      (dynamic raw) {
        if (raw is! Map) return;
        final type = raw['type'] as String?;
        switch (type) {
          case 'peer_connected':
            final peerId = raw['peerId'] as String? ?? '';
            if (peerId.isNotEmpty) {
              _controller.add(
                PeerConnectedEvent(
                  peerId,
                  peerName: raw['peerName'] as String?,
                ),
              );
            }
          case 'peer_disconnected':
            final peerId = raw['peerId'] as String? ?? '';
            if (peerId.isNotEmpty) {
              _controller.add(PeerDisconnectedEvent(peerId));
            }
          case 'frame':
            final peerId = raw['peerId'] as String? ?? '';
            final b64 = raw['data'] as String?;
            if (peerId.isNotEmpty && b64 != null) {
              _controller.add(FrameReceivedEvent(peerId, base64Decode(b64)));
            }
          case 'state':
            _controller.add(
              TransportStateEvent(
                isRunning: raw['isRunning'] as bool? ?? false,
                isWifiConnected: raw['isWifiConnected'] as bool? ?? false,
                statusMessage: raw['message'] as String? ?? '',
              ),
            );
          case 'error':
            _controller.add(
              TransportErrorEvent(raw['message'] as String? ?? 'Unknown error'),
            );
        }
      },
      onError: (Object err) {
        _controller.add(TransportErrorEvent(err.toString()));
      },
    );
  }

  @override
  Stream<P2pTransportEvent> get events => _controller.stream;

  @override
  Future<bool> requestPermissions() async {
    final granted = await _method.invokeMethod<bool>('requestPermissions');
    return granted ?? false;
  }

  @override
  Future<void> start() async {
    await _method.invokeMethod<void>('startP2p');
  }

  @override
  Future<void> stop() async {
    await _method.invokeMethod<void>('stopP2p');
  }

  @override
  Future<void> sendFrame(String peerId, Uint8List bytes) async {
    await _method.invokeMethod<void>('sendFrame', {
      'peerId': peerId,
      'data': base64Encode(bytes),
    });
  }

  @override
  Future<bool> isWifiConnected() async {
    final res = await _method.invokeMethod<bool>('isWifiConnected');
    return res ?? false;
  }

  Future<String?> getAppDataDir() async {
    return _method.invokeMethod<String>('getAppDataDir');
  }

  @override
  Future<void> dispose() async {
    await _sub?.cancel();
    await _controller.close();
  }
}

/// Deterministic in-memory P2P transport for multi-phone mesh unit tests
/// (verifies handshake, SecretBox encryption, hop forwarding, and receipt propagation).
class InMemoryP2pTransport implements P2pTransport {
  final String nodeId;
  final Map<String, InMemoryP2pTransport> _peers = {};
  final StreamController<P2pTransportEvent> _controller =
      StreamController<P2pTransportEvent>.broadcast();

  bool _running = false;
  bool wifiConnected = false;

  /// Optional observer invoked with raw wire bytes sent over the simulated link.
  final void Function(String from, String to, Uint8List wireBytes)? onWireSend;

  InMemoryP2pTransport(this.nodeId, {this.onWireSend});

  @override
  Stream<P2pTransportEvent> get events => _controller.stream;

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> start() async {
    _running = true;
    _controller.add(
      TransportStateEvent(
        isRunning: true,
        isWifiConnected: wifiConnected,
        statusMessage: 'In-memory P2P started ($nodeId)',
      ),
    );
  }

  @override
  Future<void> stop() async {
    _running = false;
    final peerIds = _peers.keys.toList();
    for (final pid in peerIds) {
      disconnectFrom(pid);
    }
    _controller.add(
      TransportStateEvent(
        isRunning: false,
        isWifiConnected: wifiConnected,
        statusMessage: 'In-memory P2P stopped ($nodeId)',
      ),
    );
  }

  void connectTo(InMemoryP2pTransport other) {
    if (!_running || !other._running) {
      throw StateError('Both transports must be started before connecting');
    }
    _peers[other.nodeId] = other;
    other._peers[nodeId] = this;

    _controller.add(PeerConnectedEvent(other.nodeId, peerName: other.nodeId));
    other._controller.add(PeerConnectedEvent(nodeId, peerName: nodeId));
  }

  void disconnectFrom(String peerId) {
    final other = _peers.remove(peerId);
    if (other != null) {
      other._peers.remove(nodeId);
      _controller.add(PeerDisconnectedEvent(peerId));
      other._controller.add(PeerDisconnectedEvent(nodeId));
    }
  }

  void setWifiConnected(bool connected) {
    wifiConnected = connected;
    _controller.add(
      TransportStateEvent(
        isRunning: _running,
        isWifiConnected: wifiConnected,
        statusMessage: wifiConnected ? 'Wi-Fi connected' : 'Offline',
      ),
    );
  }

  @override
  Future<void> sendFrame(String peerId, Uint8List bytes) async {
    final target = _peers[peerId];
    if (target == null || !_running || !target._running) return;
    final wireCopy = Uint8List.fromList(bytes);
    onWireSend?.call(nodeId, peerId, wireCopy);
    scheduleMicrotask(() {
      if (!target._controller.isClosed) {
        target._controller.add(FrameReceivedEvent(nodeId, wireCopy));
      }
    });
  }

  @override
  Future<bool> isWifiConnected() async => wifiConnected;

  @override
  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }
}
