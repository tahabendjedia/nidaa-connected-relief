import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../theme.dart';
import '../widgets.dart';

/// MO-01: shown once. Explains the two permissions; no account, no name.
class FirstRunScreen extends StatelessWidget {
  const FirstRunScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 48, 20, 20), children: [
              const Align(alignment: AlignmentDirectional.centerStart, child: Wordmark(size: 52)),
              const SizedBox(height: 16),
              const Text('اطلب المساعدة حتى دون شبكة.', style: NText.title),
              const SizedBox(height: 8),
              const Text('ينتقل نداؤك من هاتف إلى هاتف حتى يصل إلى فرق الإغاثة.', style: NText.muted),
              const SizedBox(height: 32),
              const _PermissionRow(
                icon: Icons.location_on_outlined,
                title: 'الموقع',
                hint: 'ليعرف المسعفون مكانك',
              ),
              const SizedBox(height: 12),
              const _PermissionRow(
                icon: Icons.share_location_outlined,
                title: 'الأجهزة القريبة',
                hint: 'لتمرير النداء بين الهواتف دون إنترنت',
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(children: [
              NButton('متابعة', onPressed: () => ServiceScope.read(context).completeOnboarding()),
              const SizedBox(height: 12),
              const Text('لا حساب، ولا اسم، ولا رقم هاتف', style: NText.small, textAlign: TextAlign.center),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({required this.icon, required this.title, required this.hint});

  final IconData icon;
  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) => NCard(
        child: Row(children: [
          IconBox(icon),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: NText.label),
              Text(hint, style: NText.muted),
            ]),
          ),
        ]),
      );
}
