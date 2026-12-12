import 'dart:math';

import 'package:flutter/foundation.dart';

/// What the family needs. Maps to the contract's category + condition.
enum SosNeed { trapped, medical, water, food, shelter }

/// How serious it is: 1 = minor, 2 = serious, 3 = life-threatening.
enum SosSeverity { minor, serious, critical }

/// Where the SOS is on its way, in the order the family sees it.
enum SosStatus { saved, relaying, received, assigned, delivered }

class SosDraft {
  final SosNeed need;
  final int people;
  final SosSeverity severity;
  final String note;

  const SosDraft({
    required this.need,
    required this.people,
    required this.severity,
    this.note = '',
  });
}

class SentSos {
  final String id;
  final SosNeed need;
  final DateTime createdAt;
  final SosStatus status;

  const SentSos({
    required this.id,
    required this.need,
    required this.createdAt,
    required this.status,
  });

  SentSos copyWith({SosStatus? status}) => SentSos(
        id: id,
        need: need,
        createdAt: createdAt,
        status: status ?? this.status,
      );
}

class LocationFix {
  final double lat;
  final double lon;
  final int accuracyMeters;

  const LocationFix(this.lat, this.lon, this.accuracyMeters);
}

/// Everything the screens need from the phone. The UI only talks to this.
///
/// The real implementation (sealing, the phone-to-phone mesh, upload to the
/// platform, receipts, GPS, permissions, sharing the APK) comes later and
/// replaces [DemoSosService] without changing any screen.
abstract class SosService extends ChangeNotifier {
  /// True when the platform answers (`GET /health`).
  bool get online;

  /// The family's opaque household token, shown as a QR code. Never changes.
  String get householdToken;

  /// The latest SOS from this phone that has not been delivered yet.
  SentSos? get active;

  /// True once the first-run screen has been seen.
  bool get onboarded;

  /// True if sending by SMS is available (optional feature M4).
  bool get canSendSms;

  Future<void> completeOnboarding();

  /// Best current position, or null while there is no fix.
  Future<LocationFix?> currentLocation();

  Future<SentSos> send(SosDraft draft);

  Future<void> sendBySms(SentSos sos);

  /// Opens Android's share sheet with this app's APK (Quick Share, Bluetooth).
  Future<void> shareApkFile();

  /// Wi‑Fi sharing: the temporary network the other phone joins, and the
  /// local page that serves the APK.
  WifiShareInfo get wifiShare;

  Future<void> startWifiShare();

  Future<void> stopWifiShare();
}

class WifiShareInfo {
  final String networkName;
  final String password;
  final String downloadUrl;

  /// Wi‑Fi QR security type: `WPA` (WPA2), `SAE` (WPA3 only) or `nopass`.
  final String security;

  /// Phones currently downloading, and the progress of the first one (0..1).
  final int connectedPhones;
  final double progress;

  /// False while the network and the download page are being set up.
  final bool ready;

  /// Why sharing could not start (see [ShareError]), or null.
  final String? error;

  const WifiShareInfo({
    required this.networkName,
    required this.password,
    required this.downloadUrl,
    this.security = 'WPA',
    this.connectedPhones = 0,
    this.progress = 0,
    this.ready = true,
    this.error,
  });

  /// Standard Wi‑Fi QR payload, understood by Android and iOS cameras.
  String get joinQrData => security == 'nopass'
      ? 'WIFI:S:${_esc(networkName)};T:nopass;;'
      : 'WIFI:S:${_esc(networkName)};T:$security;P:${_esc(password)};;';

  /// The Wi‑Fi QR format needs `\ ; , : "` escaped with a backslash.
  static String _esc(String v) => v.replaceAllMapped(RegExp(r'[\\;,:"]'), (m) => '\\${m[0]}');
}

/// Error codes in [WifiShareInfo.error].
abstract final class ShareError {
  static const permission = 'PERMISSION';
  static const locationOff = 'LOCATION_OFF';
  static const hotspotBusy = 'HOTSPOT_BUSY';
  static const failed = 'HOTSPOT_FAILED';
}

/// In-memory stand-in so the UI can be built and demoed before the real
/// phone logic exists. Nothing leaves the phone.
class DemoSosService extends SosService {
  DemoSosService({bool onboarded = false}) {
    _onboarded = onboarded;
  }

  final _rng = Random();
  late final String _token = List.generate(
    32,
    (_) => _rng.nextInt(16).toRadixString(16),
  ).join();

  bool _onboarded = false;
  SentSos? _active;

  @override
  bool get online => false;

  @override
  String get householdToken => _token;

  @override
  SentSos? get active => _active;

  @override
  bool get onboarded => _onboarded;

  @override
  bool get canSendSms => false;

  @override
  Future<void> completeOnboarding() async {
    _onboarded = true;
    notifyListeners();
  }

  @override
  Future<LocationFix?> currentLocation() async => const LocationFix(36.7131, 3.1793, 12);

  @override
  Future<SentSos> send(SosDraft draft) async {
    final sos = SentSos(
      id: List.generate(32, (_) => _rng.nextInt(16).toRadixString(16)).join(),
      need: draft.need,
      createdAt: DateTime.now(),
      status: SosStatus.saved,
    );
    _active = sos;
    notifyListeners();
    return sos;
  }

  /// Demo only: moves the active SOS one step forward, to show the screens.
  void advanceDemo() {
    final a = _active;
    if (a == null) return;
    if (a.status == SosStatus.delivered) {
      _active = null;
    } else {
      _active = a.copyWith(status: SosStatus.values[a.status.index + 1]);
    }
    notifyListeners();
  }

  @override
  Future<void> sendBySms(SentSos sos) async {}

  @override
  Future<void> shareApkFile() async {}

  @override
  WifiShareInfo get wifiShare => const WifiShareInfo(
        networkName: 'Nidaa-Share-4F',
        password: 'nidaa2026',
        downloadUrl: 'http://192.168.49.1:8080',
      );

  @override
  Future<void> startWifiShare() async {}

  @override
  Future<void> stopWifiShare() async {}
}
