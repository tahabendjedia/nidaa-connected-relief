import 'package:flutter/material.dart';

import '../../app/scope.dart';
import '../../app/sos_service.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets.dart';

/// MO-05: right after sending, and when the family opens their SOS later.
/// The timeline follows the receipts that come back through the phones.
class SosSentScreen extends StatelessWidget {
  const SosSentScreen({super.key, this.justSent = false});

  final bool justSent;

  @override
  Widget build(BuildContext context) {
    final service = ServiceScope.of(context);
    final sos = service.active;
    void home() => Navigator.of(context).popUntil((r) => r.isFirst);

    if (sos == null) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              const Spacer(),
              const Text('لا يوجد نداء نشط', style: NText.title),
              const Spacer(),
              NButton('العودة إلى الرئيسية', onPressed: home),
            ]),
          ),
        ),
      );
    }

    final delivered = sos.status == SosStatus.delivered;
    final title = delivered ? 'وصلت المساعدة' : (justSent ? 'حُفظ نداؤك' : S.status(sos.status));
    final subtitle = delivered
        ? 'تمّ تسليم المساعدة لأسرتك.'
        : 'ينتقل وحده عبر الهواتف القريبة. لا تحتاج لفعل شيء.';

    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 40, 20, 16), children: [
              Center(
                child: Container(
                  width: 104,
                  height: 104,
                  decoration: BoxDecoration(
                    color: NColors.card,
                    borderRadius: BorderRadius.circular(NRadius.lg + 6),
                    border: Border.all(color: NColors.border),
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: const BoxDecoration(color: NColors.success, shape: BoxShape.circle),
                    child: const Icon(Icons.check, color: Colors.white, size: 36),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(title, style: NText.display, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(subtitle, style: NText.muted, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              NCard(padding: const EdgeInsets.all(20), child: _Timeline(sos: sos)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(children: [
              NButton('العودة إلى الرئيسية', onPressed: home),
              if (service.canSendSms && !delivered) ...[
                const SizedBox(height: 8),
                NButton(
                  'إرسال برسالة SMS',
                  kind: NButtonKind.outline,
                  icon: Icons.sms_outlined,
                  onPressed: () => service.sendBySms(sos),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

enum _StepState { done, current, pending }

class _Timeline extends StatelessWidget {
  const _Timeline({required this.sos});

  final SentSos sos;

  @override
  Widget build(BuildContext context) {
    final i = sos.status.index;
    // Index of the first step not reached yet.
    final reached = <bool>[
      true, // saved on this phone
      i >= SosStatus.received.index, // left the area (we only know once the platform confirms)
      i >= SosStatus.received.index,
      i >= SosStatus.assigned.index,
    ];
    final delivered = sos.status == SosStatus.delivered;
    final steps = [
      ('محفوظ على هاتفك', S.ago(sos.createdAt)),
      ('ينتقل عبر الهواتف', reached[1] ? null : 'يُرسَل عند الاقتراب من هاتف آخر أو عند توفّر الشبكة'),
      ('وصل إلى المنصّة', null),
      (delivered ? 'وصلت المساعدة' : 'فريق في الطريق', null),
    ];
    final current = delivered ? -1 : reached.indexOf(false);
    return Column(children: [
      for (var k = 0; k < steps.length; k++)
        _TimelineStep(
          title: steps[k].$1,
          hint: steps[k].$2,
          state: delivered || reached[k] ? _StepState.done : (k == current ? _StepState.current : _StepState.pending),
          last: k == steps.length - 1,
        ),
    ]);
  }
}

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({required this.title, required this.hint, required this.state, required this.last});

  final String title;
  final String? hint;
  final _StepState state;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final marker = switch (state) {
      _StepState.done => Container(
          width: 28,
          height: 28,
          decoration: const BoxDecoration(color: NColors.success, shape: BoxShape.circle),
          child: const Icon(Icons.check, size: 16, color: Colors.white),
        ),
      _StepState.current => Container(
          width: 28,
          height: 28,
          decoration: const BoxDecoration(color: NColors.primary, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Container(width: 10, height: 10, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
        ),
      _StepState.pending => Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: NColors.border, width: 2)),
        ),
    };
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Column(children: [
          marker,
          if (!last)
            Expanded(
              child: Container(
                width: 2,
                margin: const EdgeInsets.symmetric(vertical: 4),
                color: state == _StepState.done ? NColors.success : NColors.border,
              ),
            ),
        ]),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: 2, bottom: last ? 0 : 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                title,
                style: state == _StepState.pending ? NText.body.copyWith(color: NColors.mutedForeground) : NText.label.copyWith(fontSize: 15),
              ),
              if (hint != null) Text(hint!, style: NText.small),
            ]),
          ),
        ),
      ]),
    );
  }
}
