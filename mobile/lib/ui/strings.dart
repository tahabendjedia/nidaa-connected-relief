import 'package:flutter/material.dart';

import '../app/sos_service.dart';

/// Arabic labels that depend on a value. Fixed texts live in the screens.
abstract final class S {
  static String need(SosNeed n) => switch (n) {
        SosNeed.trapped => 'محاصَر',
        SosNeed.medical => 'إسعاف',
        SosNeed.water => 'ماء',
        SosNeed.food => 'غذاء',
        SosNeed.shelter => 'مأوى',
      };

  static String needHint(SosNeed n) => switch (n) {
        SosNeed.trapped => 'أنا أو أحد معي عالق ولا نستطيع الخروج',
        SosNeed.medical => 'جريح أو مريض يحتاج علاجًا',
        SosNeed.water => 'لا يوجد ماء صالح للشرب',
        SosNeed.food => 'نحتاج طعامًا',
        SosNeed.shelter => 'لا مكان آمنًا للمبيت',
      };

  static IconData needIcon(SosNeed n) => switch (n) {
        SosNeed.trapped => Icons.warning_amber_rounded,
        SosNeed.medical => Icons.monitor_heart_outlined,
        SosNeed.water => Icons.water_drop_outlined,
        SosNeed.food => Icons.restaurant_outlined,
        SosNeed.shelter => Icons.night_shelter_outlined,
      };

  static String severity(SosSeverity s) => switch (s) {
        SosSeverity.minor => 'بسيطة',
        SosSeverity.serious => 'خطيرة',
        SosSeverity.critical => 'تهدّد الحياة',
      };

  /// Title of the active-SOS card on the home screen.
  static String status(SosStatus s) => switch (s) {
        SosStatus.saved => 'محفوظ على هاتفك',
        SosStatus.relaying => 'ينتقل عبر الهواتف',
        SosStatus.received => 'وصل إلى المنصّة',
        SosStatus.assigned => 'فريق في الطريق',
        SosStatus.delivered => 'وصلت المساعدة',
      };

  static String ago(DateTime t) {
    final m = DateTime.now().difference(t).inMinutes;
    if (m < 1) return 'الآن';
    if (m == 1) return 'منذ دقيقة';
    if (m == 2) return 'منذ دقيقتين';
    if (m < 60) return 'منذ $m ${m <= 10 ? 'دقائق' : 'دقيقة'}';
    final h = m ~/ 60;
    if (h == 1) return 'منذ ساعة';
    if (h == 2) return 'منذ ساعتين';
    return 'منذ $h ${h <= 10 ? 'ساعات' : 'ساعة'}';
  }

  static String people(int n) => n == 1
      ? 'شخص'
      : n == 2
          ? 'شخصان'
          : n <= 10
              ? 'أشخاص'
              : 'شخصًا';

  /// Short code printed under the family QR: HH-7F3A.
  static String householdCode(String token) =>
      'HH-${token.substring(0, token.length < 4 ? token.length : 4).toUpperCase()}';
}
