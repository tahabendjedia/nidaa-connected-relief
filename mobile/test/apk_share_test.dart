import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidaa_app/app/apk_share.dart';
import 'package:nidaa_app/app/sos_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding fakes every HttpClient (always 400); this test talks to
  // the real local server, so use real sockets.
  HttpOverrides.global = null;
  const channel = MethodChannel('nidaa/p2p');
  late Directory tmp;
  late File apk;
  final calls = <String>[];

  setUp(() async {
    calls.clear();
    tmp = await Directory.systemTemp.createTemp('apk_share_test');
    apk = File('${tmp.path}/base.apk');
    await apk.writeAsBytes(List<int>.generate(300000, (i) => i % 251));
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await tmp.delete(recursive: true);
  });

  void mockNative({Object? hotspot, bool allowed = true}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'requestSharePermissions':
          return allowed;
        case 'apkPath':
          return apk.path;
        case 'startApkHotspot':
          if (hotspot is PlatformException) throw hotspot;
          return hotspot;
      }
      return null;
    });
  }

  test('serves the page and the exact APK on the hotspot address, then stops', () async {
    mockNative(hotspot: {'ssid': 'DIRECT-ab;Nidaa', 'password': 'p:ss"1', 'security': 'WPA'});
    final share = ApkShare(findAddress: (_) async => '127.0.0.1');
    await share.start();

    final info = share.info;
    expect(info.error, isNull);
    expect(info.ready, isTrue);
    expect(info.downloadUrl, 'http://127.0.0.1:${ApkShare.port}/');
    expect(info.joinQrData, r'WIFI:S:DIRECT-ab\;Nidaa;T:WPA;P:p\:ss\"1;;');

    final client = HttpClient();
    final page = await (await client.getUrl(Uri.parse(info.downloadUrl))).close();
    expect(page.statusCode, 200);
    expect(await page.transform(utf8.decoder).join(), contains('href="/nidaa.apk"'));

    final res = await (await client.getUrl(Uri.parse('${info.downloadUrl}nidaa.apk'))).close();
    expect(res.statusCode, 200);
    expect(res.headers.contentType?.mimeType, 'application/vnd.android.package-archive');
    final bytes = await res.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    expect(bytes, await apk.readAsBytes());
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(share.info.progress, 1.0);
    expect(share.info.connectedPhones, 0);
    client.close(force: true);

    await share.stop();
    expect(calls, contains('stopApkHotspot'));
    expect(share.info.ready, isFalse);
    await expectLater(
      HttpClient().getUrl(Uri.parse(info.downloadUrl)).then((r) => r.close()),
      throwsA(isA<SocketException>()),
    );
  });

  test('reports the reason when the network cannot start', () async {
    mockNative(hotspot: PlatformException(code: ShareError.hotspotBusy));
    final share = ApkShare(findAddress: (_) async => '127.0.0.1');
    await share.start();
    expect(share.info.ready, isFalse);
    expect(share.info.error, ShareError.hotspotBusy);

    calls.clear();
    mockNative(allowed: false);
    await share.start();
    expect(share.info.error, ShareError.permission);
    expect(calls, isNot(contains('startApkHotspot')));
  });
}
