import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Finds the platform on the Wi-Fi or hotspot this phone is on, so nobody has
/// to type its address (D-06: the platform is a laptop on its own Wi-Fi/hotspot).
///
/// Works with no help from the server: it asks `GET /api/v1/health` on the
/// hotspot/router address first (on a laptop hotspot that *is* the laptop),
/// then on every other address of the phone's local /24 network.
/// The UDP announcement (backend/app/discovery.py) can't leave Docker, so this
/// is what finds a platform run with `docker compose`.
class PlatformFinder {
  PlatformFinder._();

  /// Android names: wlan* (Wi-Fi), swlan*/ap*/softap* (this phone's hotspot).
  /// Mobile data (rmnet*, ccmni*), Wi-Fi Direct (p2p*) and VPNs are skipped.
  static final _wifiName = RegExp(r'^(wlan|swlan|ap|softap)', caseSensitive: false);

  static const _batch = 48;
  static const _connectTimeout = Duration(milliseconds: 700);
  static const _answerTimeout = Duration(seconds: 2);

  /// This phone's private IPv4 addresses on Wi-Fi or its own hotspot.
  static Future<List<InternetAddress>> wifiAddresses() async {
    try {
      final ifs = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      return [
        for (final i in ifs)
          if (_wifiName.hasMatch(i.name))
            for (final a in i.addresses)
              if (_isPrivate(a)) a,
      ];
    } catch (_) {
      return const [];
    }
  }

  static bool _isPrivate(InternetAddress a) {
    final b = a.rawAddress;
    if (b.length != 4) return false;
    return b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 && b[1] == 168);
  }

  /// The base URL of the first address that answers like the platform, or
  /// null. About 3–6 s for a full /24 when nothing answers.
  static Future<String?> find({List<int> ports = const [8000]}) async {
    final mine = await wifiAddresses();
    if (mine.isEmpty) return null;

    final candidates = <String>[];
    for (final a in mine) {
      final b = a.rawAddress;
      final prefix = '${b[0]}.${b[1]}.${b[2]}';
      // .1 first: the router or hotspot owner, i.e. the laptop on its hotspot.
      final hosts = [1, for (var h = 2; h <= 254; h++) if (h != b[3]) h];
      if (b[3] == 1) hosts.remove(1); // this phone is the hotspot owner
      for (final h in hosts) {
        for (final p in ports) {
          candidates.add('http://$prefix.$h:$p');
        }
      }
    }

    final client = HttpClient()..connectionTimeout = _connectTimeout;
    try {
      for (var i = 0; i < candidates.length; i += _batch) {
        final slice = candidates.sublist(i, min(i + _batch, candidates.length));
        final answers = await Future.wait(slice.map((u) => _answers(client, u)));
        final hit = answers.indexOf(true);
        if (hit >= 0) return slice[hit]; // lowest address wins, so .1 first
      }
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// True if [base] answers `/api/v1/health` with 200 and a JSON `status`.
  static Future<bool> _answers(HttpClient client, String base) async {
    try {
      final req = await client.getUrl(Uri.parse('$base/api/v1/health'));
      final res = await req.close().timeout(_answerTimeout);
      if (res.statusCode != 200) {
        unawaited(res.drain<void>().catchError((_) {}));
        return false;
      }
      final body = await res.transform(utf8.decoder).join().timeout(_answerTimeout);
      final json = jsonDecode(body);
      return json is Map && json.containsKey('status');
    } catch (_) {
      return false;
    }
  }
}
