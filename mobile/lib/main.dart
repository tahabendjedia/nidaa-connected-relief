import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sodium_libs/sodium_libs.dart';
import 'crypto/nidaa_crypto.dart';
import 'data/mesh_db.dart';
import 'mesh/gateway_sync.dart';
import 'mesh/mesh_sync_engine.dart';
import 'mesh/p2p_controller.dart';
import 'mesh/sos_sender.dart';
import 'ui/family_qr_screen.dart';
import 'ui/mesh_gateway_screen.dart';
import 'ui/sos_wizard_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NidaaApp());
}

class NidaaApp extends StatelessWidget {
  final Future<NidaaRuntime> Function()? runtimeBuilder;

  const NidaaApp({super.key, this.runtimeBuilder});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'نداء',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFFF4F6F9),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0A4B78),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: NidaaHomeScreen(runtimeBuilder: runtimeBuilder),
    );
  }
}

class NidaaRuntime {
  final Sodium sodium;
  final MeshDb db;
  final NidaaCrypto crypto;
  final P2pTransportController p2p;
  final MeshSyncEngine engine;
  final GatewaySync gatewaySync;
  final VoidCallback? onEngineStateChanged;

  NidaaRuntime({
    required this.sodium,
    required this.db,
    required this.crypto,
    required this.p2p,
    required this.engine,
    required this.gatewaySync,
    this.onEngineStateChanged,
  });

  static Future<NidaaRuntime> createDefault({
    void Function()? onStateChanged,
  }) async {
    final sodium = await SodiumInit.init();
    final db = MeshDb();
    await db.init();
    await db.getOrCreateHouseholdToken();

    final savedUrl = await db.getApiBaseUrl();
    final crypto = NidaaCrypto(sodium);
    final p2p = DualP2pController();

    final engine = MeshSyncEngine(
      db: db,
      crypto: crypto,
      sendWire: p2p.sendText,
      onStateChanged: onStateChanged,
    );
    p2p.attachEngine(engine);

    final gatewaySync = GatewaySync(
      db: db,
      crypto: crypto,
      apiBaseUrl: (savedUrl != null && savedUrl.isNotEmpty)
          ? savedUrl
          : GatewaySync.defaultApiBaseUrl,
      leaveP2pGroupBeforeUpload: p2p.leaveWifiDirectGroupBeforeUpload,
    );

    return NidaaRuntime(
      sodium: sodium,
      db: db,
      crypto: crypto,
      p2p: p2p,
      engine: engine,
      gatewaySync: gatewaySync,
      onEngineStateChanged: onStateChanged,
    );
  }

  void dispose() {
    p2p.dispose();
    unawaited(db.close());
  }
}

class NidaaHomeScreen extends StatefulWidget {
  final Future<NidaaRuntime> Function()? runtimeBuilder;

  const NidaaHomeScreen({super.key, this.runtimeBuilder});

  @override
  State<NidaaHomeScreen> createState() => _NidaaHomeScreenState();
}

class _NidaaHomeScreenState extends State<NidaaHomeScreen> {
  NidaaRuntime? _runtime;
  String? _initError;

  String _householdToken = '';
  List<Map<String, dynamic>> _myRequests = const [];
  ({int relayedSos, int receipts}) _ferryCounters = (relayedSos: 0, receipts: 0);
  bool _hasInternet = false;

  double _lastLat = 36.71312;
  double _lastLon = 3.17934;
  int _lastAcc = 15;
  int _lastAge = 0;

  @override
  void initState() {
    super.initState();
    _initRuntime();
  }

  Future<void> _initRuntime() async {
    try {
      final rt = widget.runtimeBuilder != null
          ? await widget.runtimeBuilder!()
          : await NidaaRuntime.createDefault(
              onStateChanged: () {
                if (mounted) unawaited(_refreshDbState());
              },
            );

      if (!mounted) {
        rt.dispose();
        return;
      }
      setState(() => _runtime = rt);
      await _refreshDbState();
      if (widget.runtimeBuilder == null) {
        unawaited(_fetchGpsFix());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _initError = e.toString());
    }
  }

  Future<void> _refreshDbState() async {
    final rt = _runtime;
    if (rt == null) return;
    final token = await rt.db.getOrCreateHouseholdToken();
    final requests = await rt.db.getMyRequests();
    final counters = await rt.db.getFerryCounters();
    final online = await rt.gatewaySync.hasInternet();
    if (!mounted) return;
    setState(() {
      _householdToken = token;
      _myRequests = requests;
      _ferryCounters = counters;
      _hasInternet = online;
    });
  }

  Future<({double lat, double lon, int acc, int age})?> _fetchGpsFix() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return null;

      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return null;
      }

      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 6),
          ),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }
      if (pos == null) return null;

      final age = DateTime.now().difference(pos.timestamp).inSeconds;
      final fix = (
        lat: pos.latitude,
        lon: pos.longitude,
        acc: pos.accuracy.round(),
        age: age < 0 ? 0 : age,
      );
      if (mounted) {
        setState(() {
          _lastLat = fix.lat;
          _lastLon = fix.lon;
          _lastAcc = fix.acc;
          _lastAge = fix.age;
        });
      }
      return fix;
    } catch (_) {
      return null;
    }
  }

  Future<void> _openSosWizard() async {
    final rt = _runtime;
    if (rt == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => SosWizardScreen(
          initialLat: _lastLat,
          initialLon: _lastLon,
          initialAccuracyMeters: _lastAcc,
          initialFixAgeSeconds: _lastAge,
          onRefreshGps: _fetchGpsFix,
          onSubmitSos: (draft) async {
            await sendSos(
              meshDb: rt.db,
              nidaaCrypto: rt.crypto,
              gatewaySync: rt.gatewaySync,
              category: draft.category,
              severity: draft.severity,
              peopleCount: draft.peopleCount,
              condition: draft.condition,
              note: draft.note,
              lat: draft.lat,
              lon: draft.lon,
              accuracyMeters: draft.accuracyMeters,
              fixAgeSeconds: draft.fixAgeSeconds,
            );
            await _refreshDbState();
          },
        ),
      ),
    );
    await _refreshDbState();
  }

  Future<void> _openFamilyQr() async {
    if (_householdToken.isEmpty) await _refreshDbState();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FamilyQrScreen(householdToken: _householdToken),
      ),
    );
  }

  Future<void> _openMeshGateway() async {
    final rt = _runtime;
    if (rt == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MeshGatewayScreen(
          db: rt.db,
          p2p: rt.p2p,
          gatewaySync: rt.gatewaySync,
          initialCounters: _ferryCounters,
          onDbChanged: _refreshDbState,
        ),
      ),
    );
    await _refreshDbState();
  }

  void _openRequestsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFFF4F6F9),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'نداءاتي المرسلة (${_myRequests.length})',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _myRequests.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final row = _myRequests[i];
                    final status = row['my_status'] as String? ?? 'QUEUED';
                    final id = row['id'] as String? ?? '';
                    final shortId = id.length > 6 ? id.substring(0, 6) : id;
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: const Color(0xFFEFF6FF),
                            foregroundColor: const Color(0xFF0A4B78),
                            child: Text('P${row['p']}'),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _statusTitle(status),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '#$shortId • قفزات: ${row['h']}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _runtime?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rt = _runtime;
    if (_initError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('خطأ في التشغيل:\n$_initError'),
          ),
        ),
      );
    }

    if (rt == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return ListenableBuilder(
      listenable: rt.p2p,
      builder: (context, _) {
        final hasActiveSos = _myRequests.isNotEmpty;
        return Scaffold(
          backgroundColor: const Color(0xFFF4F6F9),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                children: [
                  _buildTopBar(rt),
                  if (hasActiveSos) ...[
                    const SizedBox(height: 16),
                    _buildActiveSosCard(_myRequests.first),
                  ],
                  const Spacer(),
                  _buildSosHeroButton(hasActiveSos),
                  const Spacer(),
                  _buildBottomActions(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(NidaaRuntime rt) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: const Color(0xFF0F766E),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.spa_outlined, color: Colors.white, size: 20),
        ),
        const SizedBox(width: 8),
        const Text(
          'نداء',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: Color(0xFF0F172A),
          ),
        ),
        const Spacer(),
        InkWell(
          onTap: _openMeshGateway,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _hasInternet ? Icons.wifi : Icons.wifi_off,
                  size: 14,
                  color: _hasInternet
                      ? const Color(0xFF15803D)
                      : const Color(0xFF64748B),
                ),
                const SizedBox(width: 6),
                Text(
                  _hasInternet ? 'متصل' : 'بدون شبكة',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _hasInternet
                        ? const Color(0xFF15803D)
                        : const Color(0xFF475569),
                  ),
                ),
                if (_ferryCounters.relayedSos > 0 ||
                    _ferryCounters.receipts > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${_ferryCounters.relayedSos}/${_ferryCounters.receipts}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0A4B78),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActiveSosCard(Map<String, dynamic> latest) {
    final status = latest['my_status'] as String? ?? 'QUEUED';
    final step = _statusStep(status);
    final isAssigned = status == 'ASSIGNED' || status == 'DELIVERED';

    return InkWell(
      onTap: _openRequestsSheet,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: isAssigned
                        ? const Color(0xFFDCFCE7)
                        : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    isAssigned
                        ? Icons.local_shipping_outlined
                        : Icons.cell_tower,
                    size: 18,
                    color: isAssigned
                        ? const Color(0xFF15803D)
                        : const Color(0xFF0A4B78),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _statusTitle(status),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        'نداءاتك: ${_myRequests.length} • اضغط للتفاصيل',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left, color: Color(0xFF94A3B8)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: List.generate(4, (i) {
                final active = i < step;
                return Expanded(
                  child: Container(
                    height: 5,
                    margin: EdgeInsets.only(left: i == 3 ? 0 : 5),
                    decoration: BoxDecoration(
                      color: active
                          ? (isAssigned
                              ? const Color(0xFF15803D)
                              : const Color(0xFF0A4B78))
                          : const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSosHeroButton(bool hasActiveSos) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: _openSosWizard,
          child: Container(
            width: 224,
            height: 224,
            decoration: const BoxDecoration(
              color: Color(0xFFFEF2F2),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Container(
              width: 184,
              height: 184,
              decoration: const BoxDecoration(
                color: Color(0xFFFEE2E2),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Container(
                width: 146,
                height: 146,
                decoration: BoxDecoration(
                  color: const Color(0xFFD32F2F),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFD32F2F).withValues(alpha: 0.28),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.notifications_active_outlined,
                      color: Colors.white,
                      size: 32,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      hasActiveSos ? 'نداء جديد' : 'نداء',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          hasActiveSos ? 'لحاجة أخرى، أرسل نداءً جديداً' : 'اضغط لطلب المساعدة',
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'يُحفظ نداؤك ويُرسل تلقائياً عبر الهواتف القريبة',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
        ),
      ],
    );
  }

  Widget _buildBottomActions() {
    return Row(
      children: [
        Expanded(
          child: _BottomActionTile(
            icon: Icons.qr_code_2,
            label: 'رمز أسرتي',
            onTap: _openFamilyQr,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _BottomActionTile(
            icon: Icons.hub_outlined,
            label: 'المناولة والمزامنة',
            badge: (_ferryCounters.relayedSos > 0 ||
                    _ferryCounters.receipts > 0)
                ? '${_ferryCounters.relayedSos} نداء • ${_ferryCounters.receipts} إشعار'
                : null,
            onTap: _openMeshGateway,
          ),
        ),
      ],
    );
  }

  static int _statusStep(String status) => switch (status) {
        'RECEIVED' => 3,
        'ASSIGNED' || 'DELIVERED' => 4,
        _ => 2,
      };

  static String _statusTitle(String status) => switch (status) {
        'RECEIVED' => 'وصل إلى اللجنة',
        'ASSIGNED' => 'فريق في الطريق',
        'DELIVERED' => 'تم التسليم',
        _ => 'يتنقل عبر الهواتف',
      };
}

class _BottomActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? badge;
  final VoidCallback onTap;

  const _BottomActionTile({
    required this.icon,
    required this.label,
    this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: const Color(0xFF0A4B78), size: 24),
            const SizedBox(height: 6),
            Text(
              label,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            if (badge != null) ...[
              const SizedBox(height: 2),
              Text(
                badge!,
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
