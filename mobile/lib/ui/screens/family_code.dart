import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/scope.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets.dart';

/// MO-07: the household QR the volunteer scans at delivery. Works offline.
class FamilyCodeScreen extends StatelessWidget {
  const FamilyCodeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final token = ServiceScope.of(context).householdToken;
    return Scaffold(
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const StepHeader(title: 'رمز أسرتي', subtitle: 'اعرضه على المتطوّع عند التسليم'),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                child: NCard(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    QrImageView(
                      data: token,
                      size: 240,
                      padding: EdgeInsets.zero,
                      backgroundColor: Colors.white,
                      errorCorrectionLevel: QrErrorCorrectLevel.M,
                      semanticsLabel: 'رمز الأسرة',
                      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: NColors.foreground),
                      dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: NColors.foreground),
                    ),
                    const SizedBox(height: 16),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(S.householdCode(token), style: const TextStyle(fontFamily: kHeading, fontSize: 32, fontWeight: FontWeight.w500, letterSpacing: 1)),
                    ),
                    const SizedBox(height: 8),
                    const NBadge('يعمل دون إنترنت · لا يتغيّر'),
                  ]),
                ),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 28),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.verified_user_outlined, size: 16, color: NColors.mutedForeground),
              SizedBox(width: 6),
              Flexible(child: Text('الرمز لا يحمل اسمك ولا رقم هاتفك', style: NText.small)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: NButton('إغلاق', kind: NButtonKind.outline, onPressed: () => Navigator.of(context).maybePop()),
          ),
        ]),
      ),
    );
  }
}
