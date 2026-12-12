import 'dart:convert';
import '../crypto/nidaa_crypto.dart';
import '../data/mesh_db.dart';

typedef SendWireFn = Future<void> Function(String jsonText);

enum DemoRole { free, phoneA, phoneB, phoneC }

class MeshSyncEngine {
  final MeshDb db;
  final NidaaCrypto crypto;
  final SendWireFn sendWire;
  final void Function()? onStateChanged;

  DemoRole demoRole;

  MeshSyncEngine({
    required this.db,
    required this.crypto,
    required this.sendWire,
    this.onStateChanged,
    this.demoRole = DemoRole.free,
  });

  /// Optional in-room demo lock: A connects only to B, B to A & C, C only to B.
  bool allowPeerName(String peerName) {
    final p = peerName.toUpperCase();
    switch (demoRole) {
      case DemoRole.free:
        return true;
      case DemoRole.phoneA:
        return p.contains('NIDAA_B');
      case DemoRole.phoneB:
        return p.contains('NIDAA_A') || p.contains('NIDAA_C');
      case DemoRole.phoneC:
        return p.contains('NIDAA_B');
    }
  }

  /// Call this immediately when two phones establish a P2P / BLE link.
  Future<void> sendInventory() async {
    final envs = await db.getActiveEnvelopesForWire();
    final rcpts = await db.getAllReceiptsForWire();
    final inv = {
      't': 'INV',
      'envs': envs.map((e) => e['id'] as String).toList(),
      'rcpts': rcpts.map((r) => '${r['id']}|${r['st']}').toList(),
    };
    await sendWire(jsonEncode(inv));
  }

  /// Feed every received text frame from flutter_p2p_connection / BLE into here.
  Future<void> handleIncomingText(String rawJson) async {
    Map<String, dynamic> msg;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return;
      msg = decoded;
    } catch (_) {
      return;
    }

    // 1. Peer sent its inventory -> reply with what it lacks (Receipts FIRST, then Priority SOS)
    if (msg['t'] == 'INV') {
      final peerEnvIds = Set<String>.from(
        ((msg['envs'] as List?) ?? const []).whereType<String>(),
      );
      final peerRcptKeys = Set<String>.from(
        ((msg['rcpts'] as List?) ?? const []).whereType<String>(),
      );

      final localRcpts = await db.getAllReceiptsForWire();
      for (final r in localRcpts) {
        final key = '${r['id']}|${r['st']}';
        if (!peerRcptKeys.contains(key)) {
          await sendWire(jsonEncode(r));
          await Future.delayed(const Duration(milliseconds: 40));
        }
      }

      final localEnvs = await db.getActiveEnvelopesForWire(); // already sorted p ASC
      for (final e in localEnvs) {
        if (!peerEnvIds.contains(e['id'])) {
          await sendWire(jsonEncode(e));
          await Future.delayed(const Duration(milliseconds: 40));
        }
      }
      return;
    }

    // 2. Peer sent a signed receipt -> verify Ed25519 signature -> erase matching relay SOS
    if (msg['k'] == 'RCPT') {
      if (!crypto.verifyReceipt(msg)) return;
      final isNew = await db.saveVerifiedReceipt(msg);
      // Only something new changes the screen or triggers an upload: the same
      // receipt arriving again from a second neighbour must not.
      if (!isNew) return;
      onStateChanged?.call();
      // Pass it on to the phones already linked; they drop it if they hold it,
      // so this stops by itself.
      await forwardReceipt(msg);
      return;
    }

    // 3. Peer sent a sealed SOS/AID envelope -> store blindly (hops + 1, cannot read body)
    if (msg['k'] == 'SOS' || msg['k'] == 'AID') {
      final saved = await db.saveEnvelope(msg, isMine: false);
      if (saved) {
        onStateChanged?.call();
        await _forwardEnvelope(msg);
      }
    }
  }

  /// Pushes this phone's own new SOS to every linked phone right away.
  /// (An inventory only asks the neighbour for what *we* lack, so it never
  /// carries our own new SOS out.)
  Future<void> shareOwnEnvelope(Map<String, dynamic> env) async {
    try {
      await sendWire(jsonEncode(env));
    } catch (_) {
      // No link right now: the next inventory exchange carries it.
    }
  }

  /// Sends one verified receipt to every linked phone right away, without
  /// waiting for the next inventory exchange.
  Future<void> forwardReceipt(Map<String, dynamic> receipt) async {
    try {
      await sendWire(jsonEncode({
        'k': 'RCPT',
        'id': receipt['id'],
        'st': receipt['st'],
        'ts': receipt['ts'],
        'sig': receipt['sig'],
      }));
    } catch (_) {
      // No link right now: the next inventory exchange carries it.
    }
  }

  /// Sends a newly stored relayed envelope on, with the hop count we stored.
  Future<void> _forwardEnvelope(Map<String, dynamic> env) async {
    final hops = (env['h'] as num?)?.toInt() ?? 0;
    try {
      await sendWire(jsonEncode({
        'v': env['v'] ?? 1,
        'id': env['id'],
        'k': env['k'],
        'p': env['p'],
        'exp': env['exp'],
        'h': hops + 1,
        'b': env['b'],
      }));
    } catch (_) {
      // No link right now: the next inventory exchange carries it.
    }
  }
}
