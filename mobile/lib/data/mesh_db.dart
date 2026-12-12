import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

class MeshDb {
  static const int maxEnvelopes = 200;
  static const int maxHops = 8;
  static const _statusRank = {
    'QUEUED': 0,
    'RECEIVED': 1,
    'ASSIGNED': 2,
    'DELIVERED': 3,
  };

  final int Function() _nowEpochSeconds;
  Database? _db;

  MeshDb({int Function()? nowEpochSeconds})
      : _nowEpochSeconds = nowEpochSeconds ??
            (() => DateTime.now().millisecondsSinceEpoch ~/ 1000);

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('MeshDb.init() must be called before use');
    }
    return db;
  }

  Future<void> init({Database? testDb}) async {
    if (testDb != null) {
      _db = testDb;
      await _createSchema(testDb);
      return;
    }
    final path = p.join(await getDatabasesPath(), 'nidaa_mesh.db');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, _) => _createSchema(db),
    );
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS local_identity (
        k TEXT PRIMARY KEY,
        v TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS envelopes (
        id TEXT PRIMARY KEY,
        v INTEGER NOT NULL,
        k TEXT NOT NULL,
        p INTEGER NOT NULL,
        exp INTEGER NOT NULL,
        h INTEGER NOT NULL,
        b TEXT NOT NULL,
        is_mine INTEGER NOT NULL DEFAULT 0,
        my_status TEXT NOT NULL DEFAULT 'QUEUED',
        saved_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS receipts (
        id TEXT NOT NULL,
        st TEXT NOT NULL,
        ts INTEGER NOT NULL,
        sig TEXT NOT NULL,
        PRIMARY KEY (id, st)
      )
    ''');
  }

  /// Generates Phone A's opaque 32-char household token once (zero PII, rendered as QR).
  Future<String> getOrCreateHouseholdToken() async {
    final rows = await _database.query(
      'local_identity',
      where: 'k = ?',
      whereArgs: ['hh_token'],
    );
    if (rows.isNotEmpty) return rows.first['v'] as String;
    final token = const Uuid().v4().replaceAll('-', '');
    await _database.insert('local_identity', {'k': 'hh_token', 'v': token});
    return token;
  }

  Future<int> getLastSyncTs() async {
    final rows = await _database.query(
      'local_identity',
      where: 'k = ?',
      whereArgs: ['last_sync_ts'],
    );
    return rows.isEmpty ? 0 : int.tryParse(rows.first['v'] as String) ?? 0;
  }

  Future<void> setLastSyncTs(int ts) async {
    await _database.insert(
      'local_identity',
      {'k': 'last_sync_ts', 'v': '$ts'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Small app settings kept next to the queue (first-run flag, the need of
  /// each own SOS for the UI). Never sent anywhere.
  Future<String?> getValue(String key) async {
    final rows = await _database.query('local_identity', where: 'k = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['v'] as String;
  }

  Future<void> setValue(String key, String value) async {
    await _database.insert(
      'local_identity',
      {'k': key, 'v': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getApiBaseUrl() async {
    final rows = await _database.query(
      'local_identity',
      where: 'k = ?',
      whereArgs: ['api_base_url'],
    );
    return rows.isEmpty ? null : rows.first['v'] as String;
  }

  Future<void> setApiBaseUrl(String url) async {
    await _database.insert(
      'local_identity',
      {'k': 'api_base_url', 'v': url.trim()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Saves Phone A's own sealed SOS or an incoming relayed envelope.
  /// Returns true if stored; false if duplicate, expired, over-hopped, or already receipted.
  Future<bool> saveEnvelope(Map<String, dynamic> env, {required bool isMine}) async {
    final id = env['id'];
    final b = env['b'];
    final exp = (env['exp'] as num?)?.toInt();
    final incomingHops = (env['h'] as num?)?.toInt();
    if (id is! String || id.isEmpty || b is! String || b.isEmpty || exp == null || incomingHops == null) {
      return false;
    }

    final now = _nowEpochSeconds();
    if (exp < now) return false;
    if (!isMine && incomingHops >= maxHops) return false;

    // Never re-store a relayed envelope if we already hold a verified receipt for it
    if (!isMine) {
      final hasRcpt = await _database.query(
        'receipts',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (hasRcpt.isNotEmpty) return false;
    }

    // Already held -> false. Checked explicitly (not via the insert's return
    // value): phones forward whatever this returns true for, so a wrong true
    // would bounce the same SOS between two phones forever.
    final held = await _database.query(
      'envelopes',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (held.isNotEmpty) return false;

    final hopsToStore = isMine ? 0 : incomingHops + 1;
    final inserted = await _database.insert(
      'envelopes',
      {
        'id': id,
        'v': (env['v'] as num?)?.toInt() ?? 1,
        'k': env['k'] as String? ?? 'SOS',
        'p': (env['p'] as num?)?.toInt() ?? 1,
        'exp': exp,
        'h': hopsToStore,
        'b': b,
        'is_mine': isMine ? 1 : 0,
        'my_status': 'QUEUED',
        'saved_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    if (inserted == 0) return false;
    await _enforceCap(now);
    return true;
  }

  /// Evicts expired packets first, then oldest lowest-priority relayed packets above maxEnvelopes.
  Future<void> _enforceCap(int now) async {
    await _database.delete(
      'envelopes',
      where: 'exp < ? AND is_mine = 0',
      whereArgs: [now],
    );
    final count = Sqflite.firstIntValue(
          await _database.rawQuery('SELECT COUNT(*) FROM envelopes'),
        ) ??
        0;
    if (count <= maxEnvelopes) return;

    final excess = count - maxEnvelopes;
    await _database.rawDelete('''
      DELETE FROM envelopes WHERE id IN (
        SELECT id FROM envelopes
        WHERE is_mine = 0
        ORDER BY p DESC, saved_at ASC
        LIMIT ?
      )
    ''', [excess]);
  }

  /// Stores a verified receipt, updates Phone A's UI status if own SOS,
  /// and IMMEDIATELY deletes any matching relayed SOS (blind-relay erasure).
  /// Returns true if this receipt was not held before.
  Future<bool> saveVerifiedReceipt(Map<String, dynamic> r) async {
    final id = r['id'] as String;
    final st = r['st'] as String;

    final held = await _database.query(
      'receipts',
      columns: ['id'],
      where: 'id = ? AND st = ?',
      whereArgs: [id, st],
      limit: 1,
    );
    await _database.insert(
      'receipts',
      {
        'id': id,
        'st': st,
        'ts': (r['ts'] as num).toInt(),
        'sig': r['sig'] as String,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    // Proof of automatic relay erasure
    await _database.delete(
      'envelopes',
      where: 'id = ? AND is_mine = 0',
      whereArgs: [id],
    );

    // Advance Phone A's own request status only forward (QUEUED -> RECEIVED -> ASSIGNED -> DELIVERED)
    final own = await _database.query(
      'envelopes',
      columns: ['my_status'],
      where: 'id = ? AND is_mine = 1',
      whereArgs: [id],
    );
    if (own.isNotEmpty) {
      final current = own.first['my_status'] as String;
      if ((_statusRank[st] ?? 0) > (_statusRank[current] ?? 0)) {
        await _database.update(
          'envelopes',
          {'my_status': st},
          where: 'id = ? AND is_mine = 1',
          whereArgs: [id],
        );
      }
    }
    return held.isEmpty;
  }

  /// Removes a relayed envelope rejected by the backend so it is not re-uploaded.
  Future<void> deleteRejectedEnvelope(String id) async {
    await _database.delete(
      'envelopes',
      where: 'id = ? AND is_mine = 0',
      whereArgs: [id],
    );
  }

  /// Envelopes still needing transport (all relays + own SOS still QUEUED), sorted by priority.
  Future<List<Map<String, dynamic>>> getActiveEnvelopesForWire() async {
    final now = _nowEpochSeconds();
    final rows = await _database.query(
      'envelopes',
      where: 'exp >= ? AND (is_mine = 0 OR my_status = ?)',
      whereArgs: [now, 'QUEUED'],
      orderBy: 'p ASC, saved_at ASC',
    );
    return rows
        .map((r) => {
              'v': r['v'],
              'id': r['id'],
              'k': r['k'],
              'p': r['p'],
              'exp': r['exp'],
              'h': r['h'],
              'b': r['b'],
            })
        .toList();
  }

  Future<List<Map<String, dynamic>>> getAllReceiptsForWire() async {
    final rows = await _database.query('receipts', orderBy: 'ts DESC', limit: 200);
    return rows
        .map((r) => {
              'k': 'RCPT',
              'id': r['id'],
              'st': r['st'],
              'ts': r['ts'],
              'sig': r['sig'],
            })
        .toList();
  }

  Future<List<Map<String, dynamic>>> getMyRequests() async {
    return _database.query('envelopes', where: 'is_mine = 1', orderBy: 'saved_at DESC');
  }

  /// Live counters for the Ferry Mode screen ("Carrying X sealed SOS • Y receipts").
  Future<({int relayedSos, int receipts})> getFerryCounters() async {
    final relayed = Sqflite.firstIntValue(
          await _database.rawQuery('SELECT COUNT(*) FROM envelopes WHERE is_mine = 0'),
        ) ??
        0;
    final rcpts = Sqflite.firstIntValue(
          await _database.rawQuery('SELECT COUNT(*) FROM receipts'),
        ) ??
        0;
    return (relayedSos: relayed, receipts: rcpts);
  }

  /// Forgets every SOS this phone sent or carried, their receipts and the
  /// sync cursor. Keeps the family code, the first-run flag and the server
  /// address.
  Future<void> clearSosHistory() async {
    await _database.transaction((txn) async {
      await txn.delete('envelopes');
      await txn.delete('receipts');
      await txn.delete('local_identity', where: "k = 'last_sync_ts' OR k LIKE 'need:%'");
    });
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
