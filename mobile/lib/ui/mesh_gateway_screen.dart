import 'dart:async';
import 'package:flutter/material.dart';
import '../data/mesh_db.dart';
import '../mesh/gateway_sync.dart';
import '../mesh/mesh_sync_engine.dart';
import '../mesh/p2p_controller.dart';

class MeshGatewayScreen extends StatefulWidget {
  final MeshDb db;
  final P2pTransportController p2p;
  final GatewaySync gatewaySync;
  final ({int relayedSos, int receipts}) initialCounters;
  final Future<void> Function() onDbChanged;

  const MeshGatewayScreen({
    super.key,
    required this.db,
    required this.p2p,
    required this.gatewaySync,
    required this.initialCounters,
    required this.onDbChanged,
  });

  @override
  State<MeshGatewayScreen> createState() => _MeshGatewayScreenState();
}

class _MeshGatewayScreenState extends State<MeshGatewayScreen> {
  late final TextEditingController _urlCtrl;
  late ({int relayedSos, int receipts}) _counters;
  bool _isSyncing = false;
  String _syncSummary = 'لم تتم المزامنة بعد';

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: widget.gatewaySync.apiBaseUrl);
    _counters = widget.initialCounters;
    unawaited(_refreshCounters());
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshCounters() async {
    final c = await widget.db.getFerryCounters();
    if (mounted) setState(() => _counters = c);
  }

  Future<void> _syncNow() async {
    if (_isSyncing) return;
    setState(() {
      _isSyncing = true;
      _syncSummary = 'جاري المزامنة مع السيرفر…';
    });
    try {
      final res = await widget.gatewaySync.syncWithServer();
      await _refreshCounters();
      await widget.onDbChanged();
      if (mounted) {
        setState(() {
          _syncSummary =
              'تم رفع ${res.uploaded} • استلام ${res.newReceipts} إشعار';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _syncSummary = 'تعذر الاتصال بالسيرفر: $e');
      }
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.p2p,
          builder: (context, _) {
            final p2p = widget.p2p;
            final isHostRole = p2p.role == DemoRole.phoneB;

            return Column(
              children: [
                _buildHeader(context),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                    children: [
                      _buildFerrySummaryCard(p2p),
                      const SizedBox(height: 12),
                      _buildRoleCard(p2p),
                      const SizedBox(height: 12),
                      _buildTransportCard(p2p, isHostRole),
                      const SizedBox(height: 12),
                      _buildGatewayCard(),
                      if (p2p.logs.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _buildLogsCard(p2p),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          InkWell(
            onTap: () => Navigator.of(context).pop(),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Icon(Icons.chevron_left, size: 22),
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'المناولة والمزامنة',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                Text(
                  'نقل النداءات بين الهواتف ورفعها عند توفر الشبكة',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFerrySummaryCard(P2pTransportController p2p) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0A4B78),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.hub_outlined, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'يحمل ${_counters.relayedSos} نداء مشفّر • ${_counters.receipts} إشعار',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  p2p.statusMessage,
                  style: const TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoleCard(P2pTransportController p2p) {
    return _WhiteCard(
      title: 'دور الهاتف',
      child: SegmentedButton<DemoRole>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: DemoRole.free, label: Text('حر')),
          ButtonSegment(value: DemoRole.phoneA, label: Text('أ ضحية')),
          ButtonSegment(value: DemoRole.phoneB, label: Text('ب ناقل')),
          ButtonSegment(value: DemoRole.phoneC, label: Text('ج بوابة')),
        ],
        selected: {p2p.role},
        onSelectionChanged: (sel) => unawaited(p2p.setRole(sel.first)),
      ),
    );
  }

  Widget _buildTransportCard(P2pTransportController p2p, bool isHostRole) {
    return _WhiteCard(
      title: 'الاتصال المباشر بين الهواتف',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<P2pTransportMode>(
            segments: const [
              ButtonSegment(
                value: P2pTransportMode.wifiDirect,
                icon: Icon(Icons.wifi_tethering, size: 18),
                label: Text('Wi-Fi Direct'),
              ),
              ButtonSegment(
                value: P2pTransportMode.bluetooth,
                icon: Icon(Icons.bluetooth, size: 18),
                label: Text('Bluetooth'),
              ),
            ],
            selected: {p2p.transportMode},
            onSelectionChanged: (sel) {
              unawaited(p2p.setTransportMode(sel.first));
            },
          ),
          const SizedBox(height: 12),
          if (p2p.transportMode == P2pTransportMode.bluetooth) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: p2p.isScanning
                    ? const Color(0xFFD32F2F)
                    : const Color(0xFF0A4B78),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: p2p.isScanning ? p2p.stopScan : p2p.startScan,
              icon: Icon(
                p2p.isScanning ? Icons.bluetooth_connected : Icons.bluetooth,
              ),
              label: Text(
                p2p.isScanning
                    ? 'إيقاف البلوتوث (${p2p.connectedClientCount} متصل)'
                    : 'تشغيل شبكة البلوتوث',
              ),
            ),
            const SizedBox(height: 8),
            if (p2p.discoveredPeers.isEmpty)
              const Text(
                'تأكد من تشغيل البلوتوث والموقع (GPS) على الهاتفين.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              )
            else
              ...p2p.discoveredPeers.map(
                (peer) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.bluetooth_connected,
                    color: Color(0xFF0A4B78),
                  ),
                  title: Text(peer.name),
                  subtitle: Text(peer.address, textDirection: TextDirection.ltr),
                ),
              ),
          ] else if (isHostRole) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: p2p.isHosting
                    ? const Color(0xFFD32F2F)
                    : const Color(0xFF0A4B78),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: p2p.isHosting ? p2p.stopHost : p2p.startHost,
              icon: Icon(p2p.isHosting ? Icons.stop : Icons.wifi_tethering),
              label: Text(
                p2p.isHosting
                    ? 'إيقاف مجموعة الناقل (${p2p.connectedClientCount} متصل)'
                    : 'بدء مجموعة الناقل (هاتف ب)',
              ),
            ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0A4B78),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: p2p.isScanning ? p2p.stopScan : p2p.startScan,
                    icon: Icon(p2p.isScanning ? Icons.stop : Icons.search),
                    label: Text(
                      p2p.isScanning ? 'إيقاف البحث' : 'بحث عن ناقل قريب',
                    ),
                  ),
                ),
                if (p2p.isConnectedToHost) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: p2p.disconnectClient,
                    child: const Text('فصل'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            if (p2p.discoveredPeers.isEmpty)
              const Text(
                'لم يُعثر على هواتف بعد. تأكد من تفعيل الموقع (GPS).',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              )
            else
              ...p2p.discoveredPeers.map(
                (peer) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(peer.name),
                  subtitle: Text(peer.address, textDirection: TextDirection.ltr),
                  trailing: FilledButton.tonal(
                    onPressed: () => p2p.connectPeer(peer),
                    child: const Text('اتصال'),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildGatewayCard() {
    return _WhiteCard(
      title: 'رفع النداءات إلى السيرفر (بوابة الإنترنت)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _urlCtrl,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: 'رابط السيرفر (FastAPI)',
              hintText: 'http://192.168.1.42:8000',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onChanged: (v) {
              widget.gatewaySync.apiBaseUrl = v.trim();
              unawaited(widget.db.setApiBaseUrl(v));
            },
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF15803D),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _isSyncing ? null : _syncNow,
            icon: const Icon(Icons.cloud_upload_outlined),
            label: Text(_isSyncing ? 'جاري المزامنة…' : 'مزامنة الآن'),
          ),
          const SizedBox(height: 6),
          Text(
            _syncSummary,
            style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
          ),
        ],
      ),
    );
  }

  Widget _buildLogsCard(P2pTransportController p2p) {
    return _WhiteCard(
      title: 'سجل الاتصال',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: p2p.logs
            .take(8)
            .map(
              (line) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  line,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    color: Color(0xFF475569),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

class _WhiteCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _WhiteCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
