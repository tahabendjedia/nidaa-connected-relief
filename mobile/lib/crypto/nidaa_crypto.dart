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

  /// Creates the Blind-Relay Mesh Packet Envelope ready for P2P or /mesh/sync.
  ///
  /// Matches the locked Connected Relief contract:
  ///   Envelope: {packet_id, priority, ttl, hops, created_at, sealed_payload}
  ///   Plaintext: {cat, lat, lon, acc, people, note}
  Map<String, dynamic> buildSealedEnvelope({
    required String packetId,
    required int priority, // 1=CRITICAL_SOS, 2=URGENT_AID, 3=STANDARD
    int ttl = 5,
    int hops = 0,
    int? createdAt,
    required String category, // e.g. MEDICAL | WATER | FOOD | SHELTER
    required double lat,
    required double lon,
    required double accuracyMeters,
    required int peopleCount,
    required String note,
  }) {
    final body = {
      'cat': category,
      'lat': double.parse(lat.toStringAsFixed(5)),
      'lon': double.parse(lon.toStringAsFixed(5)),
      'acc': accuracyMeters,
      'people': peopleCount,
      'note': note,
    };

    final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(body)));
    final sealedBytes = sodium.crypto.box.seal(
      message: plainBytes,
      publicKey: _boxPubKey,
    );

    return {
      'packet_id': packetId,
      'priority': priority,
      'ttl': ttl,
      'hops': hops,
      'created_at':
          createdAt ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'sealed_payload': base64Encode(sealedBytes),
    };
  }

  /// Decrypts a sealed mesh packet using the server/station X25519 keypair.
  Map<String, dynamic> decryptSealedEnvelope(
    Map<String, dynamic> envelope, {
    required Uint8List publicKey,
    required SecureKey secretKey,
  }) {
    final cipherText = base64Decode(envelope['sealed_payload'] as String);
    final plainBytes = sodium.crypto.box.sealOpen(
      cipherText: cipherText,
      publicKey: publicKey,
      secretKey: secretKey,
    );
    final body = jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;
    if (body.containsKey('packet_id') &&
        body['packet_id'] != envelope['packet_id']) {
      throw const FormatException(
        'Envelope outer packet_id does not match decrypted body packet_id',
      );
    }
    return body;
  }

  /// Verifies a receipt signed by the FastAPI server before showing status
  /// or deleting a cached SOS on a relay phone.
  bool verifyReceipt(Map<String, dynamic> receipt) {
    try {
      final packetId = receipt['packet_id'] ?? receipt['id'];
      final msg = Uint8List.fromList(
        utf8.encode('$packetId|${receipt["st"]}|${receipt["ts"]}'),
      );
      final sig = base64Decode(receipt['sig'] as String);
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
