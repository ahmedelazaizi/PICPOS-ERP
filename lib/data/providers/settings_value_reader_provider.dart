// قراءةُ قيمةِ إعدادٍ عبر مزوِّدٍ قابلٍ للاستبدال (م-ح-60 و).
//
// شاشتا مرتجع المبيعات والمشتريات تقرآن حدَّ اعتماد المرتجع، وقراءتُه صارت
// إلزامية (تعذّرُها يرفض الترحيل لا يُبتلع). وgetSettingValue دالةٌ من طبقة
// القاعدة لا يمكن تزييفُها بـFake في اختبار ويدجت (وقاعدةٌ حقيقية تعلّق على
// مؤقّتات drift)، فتُقرأ القيمةُ عبر هذا المزوِّد ويستبدله الاختبار.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// يقرأ قيمةَ إعدادٍ (null إن لم يوجد). الافتراضي: قاعدةُ البيانات.
final settingValueReaderProvider =
    Provider<Future<String?> Function(String key)>((ref) {
  return (key) => ref.read(databaseProvider).getSettingValue(key);
});
