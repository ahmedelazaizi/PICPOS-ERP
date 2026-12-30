// مصطلحاتُ المحاسبة التي لا يراها مستخدمُ «لايت»، ومَن يستعملها: الحارسُ
// البنيويّ وحارسُ الشاشات والحوارات.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// «قيد التنفيذ» و«قيد الطريق» وأخواتُها ليست محاسبة.
final RegExp accountingTerms = RegExp(
  'مركز التكلفة|مراكز التكلفة|مركز تكلفة|دليل الحسابات|الدليل المحاسبي'
  '|الأستاذ|القيد|القيود|قيود|ميزان المراجعة|قائمة الدخل|المركز المالي'
  '|القوائم المالية|السنة المالية|السنوات المالية|سنة مالية|محاسب|المحاسبة'
  '|ربط الحسابات|حساب المبيعات|حساب المشتريات|الحساب المقابل|الحساب المرتبط'
  '|إعادة التقييم|إعادة تقييم|مُرحّل|مُرحَّل|حالة الترحيل'
  r'|(?<![\u0621-\u064A])(و|ب|ل)?قيد(ُ|َ|ِ|ٌ|ٍ|اً)?(?![\u0621-\u064A])'
  '(?! (التنفيذ|الطريق|التوصيل|التحضير|التجهيز|الانتظار|التشغيل|الإرسال|القراءة|الخدمة|الدفع))',
);

/// كلُّ نصٍّ مرسومٍ الآن: النصوصُ والحقولُ والتلميحاتُ ومحتوى القوائم المبنيّة.
List<String> shownTexts(WidgetTester tester) {
  final out = <String>[];
  void add(String? s) {
    if (s != null && s.trim().isNotEmpty) out.add(s);
  }

  for (final e in find
      .byWidgetPredicate((_) => true, skipOffstage: false)
      .evaluate()) {
    final w = e.widget;
    if (w is Text) add(w.data ?? w.textSpan?.toPlainText());
    if (w is RichText) add(w.text.toPlainText());
    if (w is EditableText) add(w.controller.text);
    if (w is Tooltip) add(w.message ?? w.richMessage?.toPlainText());
    if (w is InputDecorator) {
      final d = w.decoration;
      [d.labelText, d.hintText, d.helperText, d.errorText, d.prefixText]
          .forEach(add);
    }
  }
  return out;
}

/// المصطلحاتُ المحاسبيّةُ المرسومةُ الآن (فارغةٌ في «لايت»).
Set<String> shownAccounting(WidgetTester tester) => {
      for (final s in shownTexts(tester))
        if (accountingTerms.hasMatch(s)) s,
    };