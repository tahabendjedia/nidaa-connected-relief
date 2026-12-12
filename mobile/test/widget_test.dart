import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidaa_app/app/sos_service.dart';
import 'package:nidaa_app/main.dart';

void main() {
  testWidgets('family can send an SOS in three taps and see its status', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final service = DemoSosService();
    await tester.pumpWidget(NidaaApp(service: service));
    await tester.pumpAndSettle();

    // First run, then home with the SOS button first.
    await tester.tap(find.text('متابعة'));
    await tester.pumpAndSettle();
    expect(find.text('اضغط لطلب المساعدة'), findsOneWidget);
    expect(find.text('دون شبكة'), findsOneWidget);

    // 1. SOS  2. need  3. next  4. send
    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();
    expect(find.text('ما الذي تحتاجه؟'), findsOneWidget);
    await tester.tap(find.text('إسعاف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    expect(find.text('ما مدى الخطورة؟'), findsOneWidget);
    await tester.tap(find.text('إرسال النداء'));
    await tester.pumpAndSettle();

    expect(find.text('حُفظ نداؤك'), findsOneWidget);
    expect(service.active?.need, SosNeed.medical);

    // Back home: the status card and a smaller "new SOS" button.
    await tester.tap(find.text('العودة إلى الرئيسية'));
    await tester.pumpAndSettle();
    expect(find.text('محفوظ على هاتفك'), findsOneWidget);
    expect(find.text('نداء جديد'), findsOneWidget);

    service.advanceDemo();
    service.advanceDemo();
    service.advanceDemo();
    await tester.pumpAndSettle();
    expect(find.text('فريق في الطريق'), findsOneWidget);
  });

  testWidgets('trapped skips the severity question', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(NidaaApp(service: DemoSosService(onboarded: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('محاصَر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    expect(find.text('ما مدى الخطورة؟'), findsNothing);
  });

  testWidgets('family code and share screens open from home', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(NidaaApp(service: DemoSosService(onboarded: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('رمز أسرتي'));
    await tester.pumpAndSettle();
    expect(find.text('اعرضه على المتطوّع عند التسليم'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('شارك التطبيق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('رمز QR عبر Wi‑Fi'));
    await tester.pumpAndSettle();
    expect(find.text('اسم الشبكة'), findsOneWidget);
    await tester.tap(find.text('التالي: تحميل التطبيق'));
    // The "waiting for a phone" spinner never stops, so don't wait to settle.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('يفتح صفحة التحميل في المتصفّح'), findsOneWidget);
  });
}
