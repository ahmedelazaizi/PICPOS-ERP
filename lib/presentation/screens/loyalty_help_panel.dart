import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../data/providers/providers.dart' show LoyaltyProgram, loyaltyEffectiveRate;
import '../../domain/models/loyalty_redeem_rules.dart' show pointsForValue;

/// نصُّ شرحِ «كيف تعمل نقاط الولاء؟» بأمثلةٍ رقميةٍ من إعدادات البرنامج
/// الحاليّ. دالّةٌ خالصة (قابلةٌ للاختبار بلا واجهة).
///
/// لا يَعِد بما لم يُنفَّذ: صرفُ النقاط في POS وانتهاءُ الصلاحية والقيدُ
/// المحاسبيُّ مذكورةٌ صراحةً «غير مفعّلة بعد».
List<String> loyaltyHelpLines(LoyaltyProgram? program, {double maxPercent = 50}) {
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
    ..._redeemLines(program, maxPercent),
    ..._implementedAndPending(),
  ];
}

/// الاستبدال = **خصمٌ على فاتورة البيع قبل الضريبة** (قرار المحاسب)، بمثالٍ
/// رقميّ من إعدادات البرنامج: فاتورة 100 وضريبة 16% وخصمٌ بالنقاط.
List<String> _redeemLines(LoyaltyProgram p, double maxPercent) {
  String n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(3);
  final cap = 100 * maxPercent / 100;
  final value = cap < 20 ? cap : 20.0; // خصمٌ بالنقاط على فاتورة 100
  final points = pointsForValue(value, p.redemptionRate);
  final taxable = 100 - value;
  final tax = taxable * 0.16;
  return [
    tr(
      'الاستبدال: من شاشة البيع (زر «استخدام النقاط») لعميلٍ مسجّل غير «عميل نقدي»، تُدخل قيمةً أو نسبةً أو عدد نقاط، فتتحوّل بقيمة النقطة ({p0}) إلى خصمٍ على الفاتورة قبل الضريبة. الشروط: أقل رصيد {p1} نقطة، وأقصى {p2}% من صافي الفاتورة، ويلزم اتصالٌ بالخادم وصلاحية الخصم. وتُقرَّب النقاط المستهلكة لأعلى فلا يحصل العميل على قيمةٍ مجانية.',
      {'p0': n(p.redemptionRate), 'p1': p.minRedeemPoints, 'p2': n(maxPercent)},
    ),
    tr(
      'مثال: فاتورة 100 وضريبة 16%. استبدال {p0} نقطة ⇒ خصم {p1} قبل الضريبة ⇒ الوعاء الخاضع للضريبة {p2} والضريبة {p3} والإجمالي {p4}.',
      {
        'p0': points,
        'p1': n(value),
        'p2': n(taxable),
        'p3': n(tax),
        'p4': n(taxable + tax),
      },
    ),
    tr(
      'القيد المحاسبي: عند الكسب مدين «إيراد مؤجل لنقاط الولاء» ودائن «التزام نقاط الولاء»؛ وعند الاستبدال يُقيَّد الخصمُ مدينًا على «التزام نقاط الولاء» بدل «خصم المبيعات»، والضريبة على الوعاء بعد الخصم.',
    ),
    tr(
      'المرتجع بعد الاستبدال: يُرَدّ المال بقدر ما دُفع مالاً فقط، وما موّلته النقاط يعود نقاطاً إلى رصيد العميل بنسبة المرتجع (لا نقداً). وإلغاء الفاتورة يعيد كل النقاط المستهلكة.',
    ),
  ];
}

List<String> _implementedAndPending() => [
  tr(
    'مفعّل: انتهاء صلاحية النقاط بعد 12 شهراً (قابل للضبط)، وتعليق نقاط البيع الآجل حتى السداد، وتقارير الولاء.',
  ),
];

/// نافذةُ الشرح؛ تتابع البرنامج النشط من [programs].
Future<void> showLoyaltyHelpDialog(
  BuildContext context,
  Stream<List<LoyaltyProgram>> programs, {
  double maxPercent = 50,
}) {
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
            final lines = loyaltyHelpLines(
                active.isEmpty ? null : active.first,
                maxPercent: maxPercent);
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
