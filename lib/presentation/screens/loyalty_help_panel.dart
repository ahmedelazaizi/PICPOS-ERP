import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../data/providers/providers.dart' show LoyaltyProgram, loyaltyEffectiveRate;

/// نصُّ شرحِ «كيف تعمل نقاط الولاء؟» بأمثلةٍ رقميةٍ من إعدادات البرنامج
/// الحاليّ. دالّةٌ خالصة (قابلةٌ للاختبار بلا واجهة).
///
/// لا يَعِد بما لم يُنفَّذ: صرفُ النقاط في POS وانتهاءُ الصلاحية والقيدُ
/// المحاسبيُّ مذكورةٌ صراحةً «غير مفعّلة بعد».
List<String> loyaltyHelpLines(LoyaltyProgram? program) {
  if (program == null) {
    return [
      tr('لا يوجد برنامج ولاء نشط حالياً، فلا تُكسب أي نقاط. أنشئ برنامجاً وفعّله.'),
      ..._implementedAndPending(),
    ];
  }
  final rate = loyaltyEffectiveRate(program);
  String pts(double invoice) => (invoice * rate).round().toString();
  final fmt = rate == rate.roundToDouble()
      ? rate.toStringAsFixed(0)
      : rate.toString();
  return [
    tr('البرنامج النشط: «{p0}».', {'p0': program.name}),
    tr(
      'الكسب: كل فاتورة بيع لعميل مسجّل (غير «عميل نقدي») تمنحه {p0} نقطة لكل 1 عملة من إجمالي الفاتورة. مثال: فاتورة 100 ⇒ {p1} نقطة، فاتورة 250 ⇒ {p2} نقطة (التقريب لأقرب عدد صحيح).',
      {'p0': fmt, 'p1': pts(100), 'p2': pts(250)},
    ),
    tr(
      'العكس: عند مرتجع أو استبدال أو إلغاء الفاتورة تُخصم من العميل نقاط تلك الفاتورة بنفس نسبة المرتجع. مثال: مرتجع 40% من فاتورة 100 ⇒ خصم {p0} نقطة؛ وإلغاء الفاتورة كلها ⇒ خصم {p1} نقطة. إن لم يكفِ رصيد العميل تُخصم النقاط المتاحة فقط ويُسجَّل العجز في ملاحظة الحركة.',
      {
        'p0': (((100 * rate).round()) * 0.4).round().toString(),
        'p1': pts(100),
      },
    ),
    tr(
      'التعديل اليدوي: من تبويب «أرصدة العملاء» (إضافة / خصم) لمن يملك صلاحية إدارة الولاء. الخصم يُسجَّل بإشارة سالبة ولا يُسمح بخصم أكثر من الرصيد.',
    ),
    ..._implementedAndPending(),
  ];
}

List<String> _implementedAndPending() => [
  tr(
    'غير مفعّل بعد: صرف النقاط عند البيع في نقطة البيع. لذلك حقلا «قيمة استبدال النقطة» و«أقل عدد نقاط للاستبدال» للعرض فقط ولا يؤثران حالياً.',
  ),
  tr('غير مفعّل بعد: انتهاء صلاحية النقاط والقيد المحاسبي للنقاط (قيد قرار المالك).'),
];

/// نافذةُ الشرح؛ تتابع البرنامج النشط من [programs].
Future<void> showLoyaltyHelpDialog(
  BuildContext context,
  Stream<List<LoyaltyProgram>> programs,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Icon(PhosphorIconsBold.question),
          const SizedBox(width: 8),
          Text(tr('كيف تعمل نقاط الولاء؟')),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: StreamBuilder<List<LoyaltyProgram>>(
          stream: programs,
          builder: (context, snap) {
            final active = (snap.data ?? const <LoyaltyProgram>[])
                .where((p) => p.isActive)
                .toList();
            final lines = loyaltyHelpLines(active.isEmpty ? null : active.first);
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final l in lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(l, style: const TextStyle(height: 1.5)),
                    ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إغلاق'))),
      ],
    ),
  );
}
