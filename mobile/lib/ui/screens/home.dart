import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../app/mesh_sos_service.dart';
import '../../app/scope.dart';
import '../../app/sos_service.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets.dart';
import 'family_code.dart';
import 'share_app.dart';
import 'sos_flow.dart';
import 'sos_sent.dart';

/// MO-02 / MO-06: the SOS button is the first thing on screen.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = ServiceScope.of(context);
    final active = service.active;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Row(children: [
              // Long-press the name: staff set the platform address once.
              GestureDetector(
                onLongPress: service is MeshSosService ? () => _askServer(context, service) : null,
                child: const Wordmark(),
              ),
              const Spacer(),
              ConnectionBadge(online: service.online),
            ]),
          ),
          if (service is MeshSosService)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: MeshLinkLine(service: service),
            ),
          if (active != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: ActiveSosCard(sos: active),
            ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SosButton(
                    size: active == null ? 280 : 200,
                    label: active == null ? 'نداء' : 'نداء جديد',
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NeedScreen())),
                  ),
                  const SizedBox(height: 16),
                  if (active == null) ...[
                    const Text('اضغط لطلب المساعدة', style: NText.heading),
                    const SizedBox(height: 4),
                    const Text('يُحفَظ نداؤك ويُرسَل تلقائيًا عبر الهواتف القريبة.', style: NText.muted, textAlign: TextAlign.center),
                  ] else
                    const Text('لحاجة أخرى، أرسل نداءً جديدًا', style: NText.muted, textAlign: TextAlign.center),
                  if (service is MeshSosService && service.carryingForOthers > 0) ...[
                    const SizedBox(height: 12),
                    NBadge(
                      'يحمل هاتفك ${service.carryingForOthers} نداء مختومًا لأسر أخرى',
                      color: NColors.info,
                      background: NColors.infoBg,
                    ),
                  ],
                ]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Row(children: [
              Expanded(
                child: HomeTile(
                  icon: Icons.qr_code_2,
                  label: 'رمز أسرتي',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FamilyCodeScreen())),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: HomeTile(
                  icon: Icons.share_outlined,
                  label: 'شارك التطبيق',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShareAppScreen())),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Status of the family's latest SOS, at the top of the home screen.
class ActiveSosCard extends StatelessWidget {
  const ActiveSosCard({super.key, required this.sos});

  final SentSos sos;

  @override
  Widget build(BuildContext context) {
    final service = ServiceScope.read(context);
    final done = sos.status == SosStatus.delivered;
    // Saved and relaying are both "on its way" for the family: 4 segments.
    final step = switch (sos.status) {
      SosStatus.saved => 1,
      SosStatus.relaying => 1,
      SosStatus.received => 2,
      SosStatus.assigned => 3,
      SosStatus.delivered => 4,
    };
    return GestureDetector(
      // Demo only: long-press moves the SOS one step, to show every state.
      onLongPress: service is DemoSosService ? service.advanceDemo : null,
      child: NCard(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SosSentScreen())),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconBox(
              done ? Icons.check_circle_outline : (sos.status == SosStatus.assigned ? Icons.groups_outlined : Icons.schedule),
              size: 46,
              color: done ? NColors.success : NColors.foreground,
              background: done ? NColors.successBg : NColors.muted,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(S.status(sos.status), style: NText.heading),
                Text('${S.need(sos.need)} · ${S.ago(sos.createdAt)}', style: NText.muted),
              ]),
            ),
            // Mirrored in RTL: points forward (to the left).
            const Icon(Icons.chevron_right, color: NColors.mutedForeground),
          ]),
          const SizedBox(height: 12),
          StepProgress(done: step, total: 4, color: done ? NColors.success : NColors.primary, padding: EdgeInsets.zero),
          const SizedBox(height: 12),
          Row(children: [
            const Icon(Icons.info_outline, size: 16, color: NColors.mutedForeground),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                done ? 'نتمنّى لكم السلامة.' : 'ابقَ في مكانك إن استطعت. أبقِ هاتفك مشحونًا.',
                style: NText.small,
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

Future<void> _askServer(BuildContext context, MeshSosService service) async {
  final ctrl = TextEditingController(text: service.serverUrl);
  final url = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('عنوان المنصّة', style: NText.heading),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: ctrl,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'http://192.168.1.10:8000'),
        ),
        const SizedBox(height: 12),
        Text(service.platformOnline ? 'المنصّة تجيب' : 'المنصّة لا تجيب', style: NText.small),
        const SizedBox(height: 6),
        // Diagnosis on site: recent Bluetooth links and upload errors.
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 160),
          child: SingleChildScrollView(
            child: Text(
              service.meshLog.take(15).join('\n'),
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 11, fontFamily: 'monospace', height: 1.3),
            ),
          ),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('حفظ')),
      ],
    ),
  );
  if (url != null) await service.setServerUrl(url);
}


/// One line under the header: is this phone linked to nearby phones by Bluetooth?
/// Tapping a problem line tries to fix it (restart Bluetooth, or open settings).
class MeshLinkLine extends StatelessWidget {
  const MeshLinkLine({super.key, required this.service});

  final MeshSosService service;

  @override
  Widget build(BuildContext context) {
    final n = service.nearbyPhones;
    final (IconData icon, String text, Color fg, Color bg, VoidCallback? onTap) = switch (service.meshLink) {
      MeshLink.connected => (
          Icons.bluetooth_connected,
          n == 1 ? 'متصل بهاتف قريب' : n == 2 ? 'متصل بهاتفين قريبين' : 'متصل بـ $n هواتف قريبة',
          NColors.success,
          NColors.successBg,
          null,
        ),
      MeshLink.searching => (
          Icons.bluetooth_searching,
          'البلوتوث يعمل · يبحث عن هواتف قريبة',
          NColors.info,
          NColors.infoBg,
          null,
        ),
      MeshLink.starting => (
          Icons.bluetooth,
          'جارٍ تشغيل البلوتوث…',
          NColors.mutedForeground,
          NColors.muted,
          null,
        ),
      MeshLink.bluetoothOff => (
          Icons.bluetooth_disabled,
          'البلوتوث متوقف · شغّله ليمرّ نداؤك عبر الهواتف القريبة',
          NColors.p1,
          const Color(0xFFFEF3F2),
          service.retryBluetooth,
        ),
      MeshLink.locationOff => (
          Icons.location_off_outlined,
          'شغّل الموقع ليجد هاتفك الهواتف القريبة',
          NColors.p1,
          const Color(0xFFFEF3F2),
          () => Geolocator.openLocationSettings(),
        ),
      MeshLink.noPermission => (
          Icons.block,
          'اسمح بـ«الأجهزة القريبة» · اضغط هنا',
          NColors.p1,
          const Color(0xFFFEF3F2),
          () async {
            await service.retryBluetooth();
            if (service.meshLink == MeshLink.noPermission) await Geolocator.openAppSettings();
          },
        ),
    };
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(NRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(NRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Icon(icon, size: 20, color: fg),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: fg))),
            if (onTap != null) Icon(Icons.chevron_right, size: 20, color: fg),
          ]),
        ),
      ),
    );
  }
}
