import 'dart:typed_data';
import 'package:sodium/sodium.dart';

/// Hop-by-hop authenticated link encryption between two P2P peers using
/// libsodium X25519 key exchange (`crypto_kx`) + `crypto_secretbox`.
///
/// Handshake packet format (36 bytes):
///   [4 bytes magic "NIDA"][32 bytes ephemeral kx public key]
///
/// Encrypted frame format:
///   [8 bytes big-endian txCounter][16 bytes random nonce suffix][ciphertext + 16B MAC]
class P2pLinkSession {
  static const List<int> _magic = [0x4E, 0x49, 0x44, 0x41]; // "NIDA"
  static const int helloByteLength = 36;

  final Sodium sodium;
  late final KeyPair _localKeyPair;
  SessionKeys? _sessionKeys;
  int _txCounter = 0;
  int _lastRxCounter = 0;
  bool _disposed = false;

  P2pLinkSession(this.sodium) {
    _localKeyPair = sodium.crypto.kx.keyPair();
  }

  bool get isReady => _sessionKeys != null && !_disposed;

  /// Returns the 36-byte handshake packet to send to the remote peer.
  Uint8List buildHelloPacket() {
    _ensureNotDisposed();
    final out = Uint8List(helloByteLength);
    out.setRange(0, 4, _magic);
    out.setRange(4, 36, _localKeyPair.publicKey);
    return out;
  }

  static bool isHelloPacket(Uint8List bytes) {
    if (bytes.length != helloByteLength) return false;
    for (var i = 0; i < 4; i++) {
      if (bytes[i] != _magic[i]) return false;
    }
    return true;
  }

  /// Completes the X25519 key exchange upon receiving the remote peer's HELLO.
  void completeHandshake(Uint8List peerHello) {
    _ensureNotDisposed();
    if (_sessionKeys != null) {
      throw StateError('Handshake already completed');
    }
    if (!isHelloPacket(peerHello)) {
      throw const FormatException('Invalid Nidaa P2P HELLO packet');
    }

    final peerPubKey = Uint8List.sublistView(peerHello, 4, 36);
    final cmp = _compareBytes(_localKeyPair.publicKey, peerPubKey);
    if (cmp == 0) {
      throw StateError('Peer ephemeral public key matches local key');
    }

    if (cmp < 0) {
      _sessionKeys = sodium.crypto.kx.clientSessionKeys(
        clientPublicKey: _localKeyPair.publicKey,
        clientSecretKey: _localKeyPair.secretKey,
        serverPublicKey: peerPubKey,
      );
    } else {
      _sessionKeys = sodium.crypto.kx.serverSessionKeys(
        serverPublicKey: _localKeyPair.publicKey,
        serverSecretKey: _localKeyPair.secretKey,
        clientPublicKey: peerPubKey,
      );
    }
    _localKeyPair.secretKey.dispose();
  }

  /// Encrypts a plaintext payload for transmission over Bluetooth/P2P.
  Uint8List encryptFrame(Uint8List plainBytes) {
    _ensureReady();
    _txCounter += 1;

    final nonceBytes = sodium.crypto.secretBox.nonceBytes; // 24 bytes
    final nonce = Uint8List(nonceBytes);
    final headerView = ByteData.sublistView(nonce, 0, 8);
    headerView.setUint64(0, _txCounter, Endian.big);
    final randomSuffix = sodium.randombytes.buf(nonceBytes - 8);
    nonce.setRange(8, nonceBytes, randomSuffix);

    final cipherText = sodium.crypto.secretBox.easy(
      message: plainBytes,
      nonce: nonce,
      key: _sessionKeys!.tx,
    );

    final out = Uint8List(nonceBytes + cipherText.length);
    out.setRange(0, nonceBytes, nonce);
    out.setRange(nonceBytes, out.length, cipherText);
    return out;
  }

  /// Decrypts and authenticates an incoming encrypted P2P frame.
  Uint8List decryptFrame(Uint8List encryptedFrame) {
    _ensureReady();
    final nonceBytes = sodium.crypto.secretBox.nonceBytes; // 24 bytes
    final macBytes = sodium.crypto.secretBox.macBytes; // 16 bytes
    if (encryptedFrame.length < nonceBytes + macBytes) {
      throw const FormatException('Encrypted P2P frame is too short');
    }

    final nonce = Uint8List.sublistView(encryptedFrame, 0, nonceBytes);
    final rxCounter = ByteData.sublistView(nonce, 0, 8).getUint64(0, Endian.big);
    if (rxCounter <= _lastRxCounter) {
      throw const FormatException('Replayed or out-of-order P2P frame');
    }

    final cipherText = Uint8List.sublistView(encryptedFrame, nonceBytes);
    final plainBytes = sodium.crypto.secretBox.openEasy(
      cipherText: cipherText,
      nonce: nonce,
      key: _sessionKeys!.rx,
    );

    _lastRxCounter = rxCounter;
    return plainBytes;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_sessionKeys == null) {
      _localKeyPair.secretKey.dispose();
    } else {
      _sessionKeys!.dispose();
      _sessionKeys = null;
    }
  }

  void _ensureNotDisposed() {
    if (_disposed) {
      throw StateError('P2pLinkSession has been disposed');
    }
  }

  void _ensureReady() {
    _ensureNotDisposed();
    if (_sessionKeys == null) {
      throw StateError('P2pLinkSession handshake is not complete');
    }
  }

  static int _compareBytes(Uint8List a, Uint8List b) {
    final len = a.length < b.length ? a.length : b.length;
    for (var i = 0; i < len; i++) {
      if (a[i] != b[i]) return a[i].compareTo(b[i]);
    }
    return a.length.compareTo(b.length);
  }
}
