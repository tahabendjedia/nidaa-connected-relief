import 'package:uuid/uuid.dart';
import '../crypto/nidaa_crypto.dart';
import '../data/mesh_db.dart';
import 'gateway_sync.dart';

/// Seals an SOS locally into SQLite first, then tries immediate internet upload
/// (Exit 1), falling back silently to the P2P relay queue when offline.
Future<void> sendSos({
  required MeshDb meshDb,
  required NidaaCrypto nidaaCrypto,
  required GatewaySync gatewaySync,
  required String category, // MED | WAT | FOD | SHL
  required int severity, // 1..3
  required int peopleCount,
  required String condition,
  required String note,
  required double lat,
  required double lon,
  required int accuracyMeters,
  required int fixAgeSeconds,
}) async {
  final hh = await meshDb.getOrCreateHouseholdToken();
  final msgId = const Uuid().v4().replaceAll('-', '');
  final exp = (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 48 * 3600;

  final env = nidaaCrypto.buildSealedEnvelope(
    messageId: msgId,
    kind: 'SOS',
    priority: severity == 3 ? 1 : (severity == 2 ? 2 : 3),
    expiryEpoch: exp,
    category: category,
    severity: severity,
    lat: lat,
    lon: lon,
    accuracyMeters: accuracyMeters,
    fixAgeSeconds: fixAgeSeconds,
    peopleCount: peopleCount,
    condition: condition,
    note: note,
    householdToken: hh,
  );

  // Always seal and persist locally first
  await meshDb.saveEnvelope(env, isMine: true);

  // Exit 1: Try internet if online; otherwise stays queued for P2P relay
  try {
    await gatewaySync.syncWithServer();
  } catch (_) {
    // Offline or unreachable -> stays in SQLite for next peer contact
  }
}
