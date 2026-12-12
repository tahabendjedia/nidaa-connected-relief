import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/scope.dart';
import '../../app/sos_service.dart';
import '../theme.dart';
import '../widgets.dart';

/// MO-08: give the app to a phone that doesn't have it.
class ShareAppScreen extends StatelessWidget {
  const ShareAppScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = ServiceScope.read(context);
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const StepHeader(title: 'شارك تطبيق نداء', subtitle: 'مع هاتف لا يملك التطبيق'),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), children: [
              _ShareOption(
                icon: Icons.bluetooth,
                title: 'Quick Share أو بلوتوث',
                badge: 'الأسرع',
                hint: 'يفتح قائمة المشاركة في أندرويد لإرسال ملف التطبيق مباشرة.',
                onTap: service.shareApkFile,
              ),
              const SizedBox(height: 12),
              _ShareOption(
                icon: Icons.qr_code_2,
                title: 'رمز QR عبر Wi‑Fi',
                hint: 'يُنشئ هاتفك شبكة مؤقتة، والهاتف الآخر يمسح رمزين بكاميرته.',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WifiJoinScreen())),
              ),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: InfoBox('على الهاتف الآخر: اسمح بالتثبيت من هذا المصدر عند السؤال (أندرويد 8 أو أحدث).'),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Text('يُرسَل التطبيق فقط، ولا تُرسَل نداءاتك ولا بيانات أسرتك.', style: NText.small, textAlign: TextAlign.center),
          ),
        ]),
      ),
    );
  }
}

class _ShareOption extends StatelessWidget {
  const _ShareOption({required this.icon, required this.title, required this.hint, required this.onTap, this.badge});

  final IconData icon;
  final String title;
  final String hint;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => NCard(
        onTap: onTap,
        padding: const EdgeInsets.all(20),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconBox(icon, size: 56),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(title, style: NText.heading),
                if (badge != null) NBadge(badge!),
              ]),
              const SizedBox(height: 4),
              Text(hint, style: NText.muted),
            ]),
          ),
        ]),
      );
}

/// Large QR on a card with lines of text under it.
class _QrCard extends StatelessWidget {
  const _QrCard({required this.data, required this.children});

  final String data;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => NCard(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          QrImageView(
            data: data,
            size: 220,
            padding: EdgeInsets.zero,
            backgroundColor: Colors.white,
            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: NColors.foreground),
            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: NColors.foreground),
          ),
          const SizedBox(height: 16),
          ...children,
        ]),
      );
}

Widget _ltr(String s, {TextStyle style = NText.label}) =>
    Directionality(textDirection: TextDirection.ltr, child: Text(s, style: style, textAlign: TextAlign.center));

/// MO-09a: step 1, the other phone joins this phone's temporary network.
class WifiJoinScreen extends StatefulWidget {
  const WifiJoinScreen({super.key});

  @override
  State<WifiJoinScreen> createState() => _WifiJoinScreenState();
}

class _WifiJoinScreenState extends State<WifiJoinScreen> {
  late final SosService _service = ServiceScope.read(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _service.startWifiShare());
  }

  void _stop() {
    _service.stopWifiShare();
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final info = ServiceScope.of(context).wifiShare;
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const StepHeader(title: 'انضمّ إلى شبكة هذا الهاتف', subtitle: 'الخطوة 1 من 2 · امسح بكاميرا الهاتف الآخر'),
          const StepProgress(done: 1, total: 2, color: NColors.primary),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 16), children: [
              _QrCard(data: info.joinQrData, children: [
                const Text('اسم الشبكة', style: NText.small),
                _ltr(info.networkName),
                const SizedBox(height: 8),
                const Text('كلمة السر', style: NText.small),
                _ltr(info.password),
              ]),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(children: [
              NButton('التالي: تحميل التطبيق', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WifiDownloadScreen()))),
              const SizedBox(height: 8),
              NButton('إيقاف المشاركة', kind: NButtonKind.outline, onPressed: _stop),
              const SizedBox(height: 8),
              const Text('تتوقّف بعد 10 دقائق أو عند إغلاق الشاشة', style: NText.small),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// MO-09b: step 2, the other phone opens the download page.
class WifiDownloadScreen extends StatelessWidget {
  const WifiDownloadScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = ServiceScope.of(context);
    final info = service.wifiShare;
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const StepHeader(title: 'حمّل التطبيق', subtitle: 'الخطوة 2 من 2 · امسح بكاميرا الهاتف الآخر'),
          const StepProgress(done: 2, total: 2, color: NColors.primary),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 16), children: [
              _QrCard(data: info.downloadUrl, children: [
                const Text('يفتح صفحة التحميل في المتصفّح', style: NText.small),
                _ltr(info.downloadUrl, style: NText.muted),
              ]),
              const SizedBox(height: 12),
              NCard(
                child: info.connectedPhones == 0
                    ? const Row(children: [
                        SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 12),
                        Text('بانتظار هاتف…', style: NText.muted),
                      ])
                    : Column(children: [
                        Row(children: [
                          const Icon(Icons.smartphone, size: 18),
                          const SizedBox(width: 8),
                          Text(info.connectedPhones == 1 ? 'هاتف واحد متّصل' : '${info.connectedPhones} هواتف متّصلة', style: NText.label.copyWith(fontSize: 15)),
                          const Spacer(),
                          Text('${(info.progress * 100).round()}%', style: NText.muted),
                        ]),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(value: info.progress, minHeight: 8, color: NColors.primary, backgroundColor: NColors.muted),
                        ),
                      ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(children: [
              NButton('إيقاف المشاركة', kind: NButtonKind.outline, onPressed: () {
                service.stopWifiShare();
                Navigator.of(context).popUntil((r) => r.isFirst);
              }),
              const SizedBox(height: 8),
              const Text('تتوقّف بعد 10 دقائق أو عند إغلاق الشاشة', style: NText.small),
            ]),
          ),
        ]),
      ),
    );
  }
}
