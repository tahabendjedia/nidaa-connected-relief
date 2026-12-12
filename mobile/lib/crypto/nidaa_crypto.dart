import 'dart:convert';
import 'dart:typed_data';
import 'package:sodium/sodium.dart';
import '../config/keys.dart';

class NidaaCrypto {
  final Sodium sodium;
  final Uint8List _boxPubKey;
  final Uint8List _signPubKey;

  NidaaCrypto(this.sodium)
      : _boxPubKey = base64Decode(PlatformKeys.boxPublicKeyB64),
        _signPubKey = base64Decode(PlatformKeys.signPublicKeyB64);

  /// Creates the compact Blind-Relay Mesh Packet Envelope matching FastAPI's
  /// `SealedEnvelopeIn` and `open_envelope()` contract.
  ///
  /// Outer envelope: `{v, id, k, p, exp, h, b}`
  /// Sealed body: `{id, p, exp, cat, sev, lat, lon, acc, age, n, cnd, nt, hh}`
  Map<String, dynamic> buildSealedEnvelope({
    required String messageId,
    String kind = 'SOS',
    required int priority, // 1=CRITICAL_SOS, 2=URGENT_AID, 3=STANDARD
    required int expiryEpoch,
    int hops = 0,
    required String category, // MED | WAT | FOD | SHL
    required int severity, // 1..3
    required double lat,
    required double lon,
    required int accuracyMeters,
    required int fixAgeSeconds,
    required int peopleCount,
    required String condition,
    required String note,
    required String householdToken,
  }) {
    final body = {
      'id': messageId,
      'p': priority,
      'exp': expiryEpoch,
      'cat': category,
      'sev': severity,
      'lat': double.parse(lat.toStringAsFixed(5)),
      'lon': double.parse(lon.toStringAsFixed(5)),
      'acc': accuracyMeters,
      'age': fixAgeSeconds,
      'n': peopleCount,
      'cnd': condition,
      'nt': note,
      'hh': householdToken,
    };

    final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(body)));
    final sealedBytes = sodium.crypto.box.seal(
      message: plainBytes,
      publicKey: _boxPubKey,
    );

    return {
      'v': 1,
      'id': messageId,
      'k': kind,
      'p': priority,
      'exp': expiryEpoch,
      'h': hops,
      'b': base64Encode(sealedBytes),
    };
  }

  /// Decrypts a sealed mesh packet using the server/station X25519 keypair
  /// and verifies immutable routing headers `(id, p, exp)`.
  Map<String, dynamic> decryptSealedEnvelope(
    Map<String, dynamic> envelope, {
    required Uint8List publicKey,
    required SecureKey secretKey,
  }) {
    final cipherText = base64Decode(envelope['b'] as String);
    final plainBytes = sodium.crypto.box.sealOpen(
      cipherText: cipherText,
      publicKey: publicKey,
      secretKey: secretKey,
    );
    final body = jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;
    if (body['id'] != envelope['id'] ||
        body['p'] != envelope['p'] ||
        body['exp'] != envelope['exp']) {
      throw const FormatException('Header tampering detected');
    }
    return body;
  }

  /// Verifies an Ed25519-signed receipt (`id|st|ts`) from the FastAPI server
  /// before updating local status or deleting a cached relay SOS.
  bool verifyReceipt(Map<String, dynamic> receipt) {
    try {
      if (receipt['k'] != 'RCPT') return false;
      final id = receipt['id'] as String?;
      final st = receipt['st'] as String?;
      final ts = receipt['ts'];
      final sigB64 = receipt['sig'] as String?;
      if (id == null || st == null || ts == null || sigB64 == null) {
        return false;
      }
      final msg = Uint8List.fromList(utf8.encode('$id|$st|$ts'));
      final sig = base64Decode(sigB64);
      return sodium.crypto.sign.verifyDetached(
        signature: sig,
        message: msg,
        publicKey: _signPubKey,
      );
    } catch (_) {
      return false;
    }
  }
}
