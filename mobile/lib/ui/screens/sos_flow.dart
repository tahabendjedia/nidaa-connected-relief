import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../app/sos_service.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets.dart';
import 'sos_sent.dart';

/// MO-03: step 1 of 2, what the family needs. One tap, then "التالي".
class NeedScreen extends StatefulWidget {
  const NeedScreen({super.key});

  @override
  State<NeedScreen> createState() => _NeedScreenState();
}

class _NeedScreenState extends State<NeedScreen> {
  SosNeed? _need;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const StepHeader(title: 'ما الذي تحتاجه؟', subtitle: 'الخطوة 1 من 2'),
          const StepProgress(done: 1, total: 2),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              itemCount: SosNeed.values.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final n = SosNeed.values[i];
                final selected = n == _need;
                return NCard(
                  selected: selected,
                  onTap: () => setState(() => _need = n),
                  child: Row(children: [
                    IconBox(
                      S.needIcon(n),
                      size: 52,
                      color: n == SosNeed.trapped ? NColors.p1 : NColors.foreground,
                      background: n == SosNeed.trapped ? NColors.p1.withValues(alpha: 0.08) : NColors.muted,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(S.need(n), style: NText.heading),
                        Text(S.needHint(n), style: NText.muted),
                      ]),
                    ),
                    if (selected) const Icon(Icons.check_circle, color: NColors.primary),
                  ]),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: NButton(
              'التالي',
              onPressed: _need == null
                  ? null
                  : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DetailsScreen(need: _need!))),
            ),
          ),
        ]),
      ),
    );
  }
}

/// MO-04: step 2 of 2, a few details, then the red send button.
class DetailsScreen extends StatefulWidget {
  const DetailsScreen({super.key, required this.need});

  final SosNeed need;

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  int _people = 1;
  SosSeverity _severity = SosSeverity.serious;
  final _note = TextEditingController();
  late final Future<LocationFix?> _fix = ServiceScope.read(context).currentLocation();
  bool _busy = false;

  /// Trapped is always the highest priority: no severity question.
  bool get _askSeverity => widget.need != SosNeed.trapped;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    final service = ServiceScope.read(context);
    await service.send(SosDraft(
      need: widget.need,
      people: _people,
      severity: _askSeverity ? _severity : SosSeverity.critical,
      note: _note.text.trim(),
    ));
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const SosSentScreen(justSent: true)),
      (route) => route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          StepHeader(title: 'تفاصيل قليلة', subtitle: 'الخطوة 2 من 2 · ${S.need(widget.need)}'),
          const StepProgress(done: 2, total: 2),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 16), children: [
              const Text('كم شخصًا معك؟', style: NText.heading),
              const SizedBox(height: 8),
              _PeopleStepper(value: _people, onChanged: (v) => setState(() => _people = v)),
              if (_askSeverity) ...[
                const SizedBox(height: 24),
                const Text('ما مدى الخطورة؟', style: NText.heading),
                const SizedBox(height: 8),
                Row(children: [
                  for (final s in SosSeverity.values) ...[
                    if (s != SosSeverity.values.first) const SizedBox(width: 8),
                    Expanded(child: _SeverityOption(severity: s, selected: s == _severity, onTap: () => setState(() => _severity = s))),
                  ],
                ]),
              ],
              const SizedBox(height: 24),
              FutureBuilder<LocationFix?>(
                future: _fix,
                builder: (context, snap) {
                  final fix = snap.data;
                  final waiting = snap.connectionState != ConnectionState.done;
                  return NCard(
                    child: Row(children: [
                      const IconBox(Icons.location_on_outlined, size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            fix != null ? 'موقعك يُضاف تلقائيًا' : (waiting ? 'جارٍ تحديد موقعك…' : 'لم نحدّد موقعك بعد'),
                            style: NText.label.copyWith(fontSize: 15),
                          ),
                          Text(
                            fix != null ? 'دقّة ± ${fix.accuracyMeters} م' : 'يُرسَل النداء رغم ذلك، اكتب مكانك في الملاحظة',
                            style: NText.small,
                          ),
                        ]),
                      ),
                      if (fix != null)
                        const Icon(Icons.check, color: NColors.success)
                      else if (waiting)
                        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    ]),
                  );
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                maxLength: 60,
                textInputAction: TextInputAction.done,
                style: NText.body,
                decoration: InputDecoration(
                  hintText: 'ملاحظة قصيرة (اختياري)',
                  hintStyle: NText.muted,
                  prefixIcon: const Icon(Icons.chat_bubble_outline, size: 20),
                  filled: true,
                  fillColor: NColors.card,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(NRadius.lg), borderSide: const BorderSide(color: NColors.border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(NRadius.lg), borderSide: const BorderSide(color: NColors.border)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(NRadius.lg), borderSide: const BorderSide(color: NColors.ring, width: 2)),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: NButton('إرسال النداء', kind: NButtonKind.danger, icon: Icons.campaign_outlined, busy: _busy, onPressed: _send),
          ),
        ]),
      ),
    );
  }
}

class _PeopleStepper extends StatelessWidget {
  const _PeopleStepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget square(IconData icon, VoidCallback? onTap, String label) => SizedBox(
          width: 64,
          height: 64,
          child: OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              backgroundColor: NColors.card,
              side: const BorderSide(color: NColors.border),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(NRadius.lg)),
            ),
            child: Icon(icon, color: NColors.foreground, semanticLabel: label),
          ),
        );
    return Row(children: [
      square(Icons.add, value < 50 ? () => onChanged(value + 1) : null, 'زيادة'),
      const SizedBox(width: 8),
      Expanded(
        child: Container(
          height: 72,
          decoration: BoxDecoration(
            color: NColors.card,
            borderRadius: BorderRadius.circular(NRadius.lg),
            border: Border.all(color: NColors.border),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
            Text('$value', style: const TextStyle(fontFamily: kHeading, fontSize: 34, fontWeight: FontWeight.w500)),
            const SizedBox(width: 8),
            Text(S.people(value), style: NText.muted),
          ]),
        ),
      ),
      const SizedBox(width: 8),
      square(Icons.remove, value > 1 ? () => onChanged(value - 1) : null, 'إنقاص'),
    ]);
  }
}

class _SeverityOption extends StatelessWidget {
  const _SeverityOption({required this.severity, required this.selected, required this.onTap});

  final SosSeverity severity;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dot = switch (severity) {
      SosSeverity.minor => NColors.success,
      SosSeverity.serious => NColors.p2,
      SosSeverity.critical => NColors.p1,
    };
    return NCard(
      selected: selected,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Column(children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
        const SizedBox(height: 8),
        Text(S.severity(severity), style: NText.label.copyWith(fontSize: 15), textAlign: TextAlign.center),
      ]),
    );
  }
}
