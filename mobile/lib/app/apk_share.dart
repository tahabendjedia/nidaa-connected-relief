import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'sos_service.dart';

/// "Share the app" with a phone that doesn't have it, with no internet:
///
/// 1. This phone opens a temporary Wi‑Fi network (Android local-only hotspot,
///    native side in ApkHotspot.kt). The first QR joins it.
/// 2. It serves a small download page and its own APK on that network. The
///    second QR opens the page in the other phone's browser.
///
/// Only the app is served: no SOS, no family data. Stops after 10 minutes.
class ApkShare extends ChangeNotifier {
  ApkShare({
    MethodChannel? channel,
    @visibleForTesting Future<String?> Function(Map<String, String> before)? findAddress,
  })  : _method = channel ?? const MethodChannel('nidaa/p2p'),
        _findAddress = findAddress ?? _hotspotAddress;

  static const int port = 8080;
  static const Duration stopAfter = Duration(minutes: 10);

  final MethodChannel _method;
  final Future<String?> Function(Map<String, String> before) _findAddress;

  HttpServer? _server;
  Timer? _autoStop;
  bool _starting = false;
  String _ssid = '';
  String _password = '';
  String _security = 'WPA';
  String _url = '';
  String? _error;
  int _downloads = 0;
  double _progress = 0;
  DateTime _lastNotify = DateTime(2000);

  WifiShareInfo get info => WifiShareInfo(
        networkName: _ssid,
        password: _password,
        security: _security,
        downloadUrl: _url,
        connectedPhones: _downloads,
        progress: _progress,
        ready: _url.isNotEmpty,
        error: _error,
      );

  Future<void> start() async {
    if (_starting || _server != null) return;
    _starting = true;
    _error = null;
    notifyListeners();
    try {
      final allowed = await _method.invokeMethod<bool>('requestSharePermissions') ?? false;
      if (!allowed) {
        _error = ShareError.permission;
        return;
      }
      final apkPath = await _method.invokeMethod<String>('apkPath');
      if (apkPath == null || !await File(apkPath).exists()) {
        _error = ShareError.failed;
        return;
      }

      final before = await _ipv4s();
      final hs = Map<String, dynamic>.from(
        await _method.invokeMethod<Map<dynamic, dynamic>>('startApkHotspot') ?? const {},
      );
      _ssid = hs['ssid'] as String? ?? '';
      _password = hs['password'] as String? ?? '';
      _security = hs['security'] as String? ?? 'WPA';

      final ip = await _findAddress(before);
      if (ip == null || _ssid.isEmpty) {
        _error = ShareError.failed;
        await _stopHotspot();
        return;
      }

      final server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
      _server = server;
      server.listen((req) => _handle(req, File(apkPath)), onError: (_) {});
      _url = 'http://$ip:$port/';
      _autoStop = Timer(stopAfter, () => unawaited(stop()));
    } on PlatformException catch (e) {
      _error = switch (e.code) {
        ShareError.permission || ShareError.locationOff || ShareError.hotspotBusy => e.code,
        _ => ShareError.failed,
      };
      await _stopHotspot();
    } catch (_) {
      _error = ShareError.failed;
      await _stopHotspot();
    } finally {
      _starting = false;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    _autoStop?.cancel();
    _autoStop = null;
    final server = _server;
    _server = null;
    await server?.close(force: true);
    await _stopHotspot();
    _ssid = '';
    _password = '';
    _url = '';
    _downloads = 0;
    _progress = 0;
    notifyListeners();
  }

  Future<void> _stopHotspot() async {
    try {
      await _method.invokeMethod<void>('stopApkHotspot');
    } catch (_) {}
  }

  // ── Finding this phone's address on the new network ──────────────────

  static Future<Map<String, String>> _ipv4s() async {
    try {
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
      return {
        for (final i in ifs)
          for (final a in i.addresses) a.address: i.name,
      };
    } catch (_) {
      return const {};
    }
  }

  /// The address that appeared when the hotspot started (the interface name
  /// differs by phone: swlan0, ap0, wlan1…). Waits up to 5 s for it.
  static Future<String?> _hotspotAddress(Map<String, String> before) async {
    final apName = RegExp(r'^(swlan|ap|softap|wlan[1-9])', caseSensitive: false);
    for (var i = 0; i < 17; i++) {
      final now = await _ipv4s();
      for (final e in now.entries) {
        if (!before.containsKey(e.key) && _isPrivate(e.key)) return e.key;
      }
      if (i < 16) await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    // Already running from an earlier share: take the hotspot-looking one.
    final now = await _ipv4s();
    for (final e in now.entries) {
      if (apName.hasMatch(e.value) && _isPrivate(e.key)) return e.key;
    }
    return null;
  }

  static bool _isPrivate(String ip) =>
      ip.startsWith('192.168.') || ip.startsWith('10.') || RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip);

  // ── The download page and the APK ─────────────────────────────────────

  Future<void> _handle(HttpRequest req, File apk) async {
    final res = req.response;
    if (req.uri.path != '/nidaa.apk') {
      // Any other path (including the phone's own checks) gets the page.
      res.headers.contentType = ContentType.html;
      res.headers.set('Cache-Control', 'no-store');
      res.write(_page);
      await res.close().catchError((_) {});
      return;
    }

    var counted = false;
    try {
      final total = await apk.length();
      res.headers.contentType = ContentType('application', 'vnd.android.package-archive');
      res.headers.set('Content-Disposition', 'attachment; filename="nidaa.apk"');
      res.contentLength = total;
      if (req.method == 'HEAD') {
        await res.close();
        return;
      }
      _downloads++;
      counted = true;
      _progress = 0;
      notifyListeners();
      var sent = 0;
      await res.addStream(apk.openRead().map((chunk) {
        sent += chunk.length;
        _progress = total == 0 ? 1 : sent / total;
        final now = DateTime.now();
        if (now.difference(_lastNotify).inMilliseconds > 250) {
          _lastNotify = now;
          notifyListeners();
        }
        return chunk;
      }));
      await res.close();
    } catch (_) {
      // The other phone left mid-download.
      try {
        await res.close();
      } catch (_) {}
    } finally {
      if (counted) {
        _downloads--;
        notifyListeners();
      }
    }
  }

  static const String _page = '''<!doctype html>
<html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>نداء</title>
<style>
body{font-family:system-ui,sans-serif;margin:0;padding:24px;background:#fff;color:#111;line-height:1.6}
h1{font-size:28px;margin:0 0 8px}
p{font-size:18px;margin:0 0 16px}
a.b{display:block;text-align:center;background:#c8102e;color:#fff;text-decoration:none;font-size:22px;font-weight:600;padding:18px;border-radius:12px;margin:24px 0}
ol{font-size:17px;padding-inline-start:22px}
small{color:#555;font-size:15px}
</style></head><body>
<h1>تطبيق نداء</h1>
<p>للنداء عند انقطاع الشبكة: يمرّ نداؤك عبر الهواتف القريبة حتى يصل إلى فرق الإغاثة.</p>
<a class="b" href="/nidaa.apk" download="nidaa.apk">تحميل التطبيق</a>
<ol>
<li>اضغط «تحميل التطبيق» وانتظر انتهاء التحميل.</li>
<li>افتح الملف <b>nidaa.apk</b>.</li>
<li>إذا سُئلت: اسمح بالتثبيت من هذا المصدر، ثم «تثبيت».</li>
</ol>
<small>يُرسَل التطبيق فقط، دون أي نداءات أو بيانات.</small>
</body></html>''';

  @override
  void dispose() {
    _autoStop?.cancel();
    unawaited(_server?.close(force: true));
    _server = null;
    unawaited(_stopHotspot());
    super.dispose();
  }
}
