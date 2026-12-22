// غلافُ إخفاء واجهات الفوترة التشغيليّة حين المفتاحُ الرئيسيّ مطفأ.
//
// قرارُ المالك والمحاسب (6-12): مفتاحٌ رئيسيٌّ يلغي الفوترةَ الإلكترونيّة وحدَها
// والبيعُ والطباعةُ والشراءُ تعمل. فشاشةُ الفوترة التشغيليّة (قوائمُ الإرسال
// والمتابعة) لا تُبنى ما لم يكن `EInvoiceGate.effective`، ويظهر بدلَها بيانٌ
// بالسبب. أمّا **قسمُ التفعيل** في الإعدادات فلا يمرّ من هنا أبداً: لا يُفعَّل
// مفتاحٌ لا تُرى شاشةُ تفعيله.
//
// الشاشةُ الأصليّة (`e_invoicing_picpos_screen.dart`) لم تُلمَس: الغلافُ
// يلفّها من الخارج في كتالوج الشاشات.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/config/einvoice_gate.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/e_invoicing_providers.dart'
    show eInvoiceGateProvider;

/// نصُّ حالة الحكم بالعربيّة (مشتقٌّ من [EInvoiceGate.reason] لا مخمَّن).
///
/// ⚠️ سلسلةُ `if` لا `switch`: `tr()` تحت `switch` يُجمَّد في الاستخراج.
String eInvoiceGateReasonText(EInvoiceGateReason reason) {
  if (reason == EInvoiceGateReason.ok) {
    return tr('الفوترة الإلكترونية فعّالة والإرسال مسموح.');
  }
  if (reason == EInvoiceGateReason.masterOff) {
    return tr(
        'الفوترة الإلكترونية مطفأة: المفتاح الرئيسي مطفأ (الوضع الافتراضي). البيع والطباعة والشراء تعمل كالمعتاد.');
  }
  if (reason == EInvoiceGateReason.noProvider) {
    return tr(
        'المفتاح مفعّل لكن ملف دولة هذه الشركة لا يعرّف منصة فوترة إلكترونية.');
  }
  if (reason == EInvoiceGateReason.notLicensed) {
    return tr('الفوترة الإلكترونية غير مرخّصة لهذه الشركة.');
  }
  if (reason == EInvoiceGateReason.taxpayerKindMissing) {
    return tr('نوع المكلَّف غير محدد: حدّده لاستكمال الفوترة.');
  }
  if (reason == EInvoiceGateReason.serviceNotConformant) {
    return tr(
        'الفوترة فعّالة (الشروط والواجهات تعمل)، لكن الإرسال إلى المنصة متوقف: خدمة الدولة لا تطابق دليل الربط المعتمد بعد.');
  }
  if (reason == EInvoiceGateReason.noProviderConfig) {
    return tr(
        'الفوترة فعّالة، والإرسال بانتظار إعداد بيانات اتصال المنصة وتفعيلها.');
  }
  return tr('الفوترة فعّالة، والإرسال بانتظار تاريخ بدء صالح.');
}

/// يعرض [child] فقط حين الفوترةُ الإلكترونيّةُ فعّالة (`effective`)؛ وإلّا بياناً.
class EInvoiceGateScope extends ConsumerWidget {
  const EInvoiceGateScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gate = ref.watch(eInvoiceGateProvider);
    return gate.when(
      data: (g) => g.effective ? child : _GateOffNotice(gate: g),
      loading: () => const Center(child: CircularProgressIndicator()),
      // الفشلُ يُقفِل: حكمٌ لا يُعرف لا تُفتح له الفوترة.
      error: (_, _) => const _GateOffNotice(gate: EInvoiceGate.off),
    );
  }
}

class _GateOffNotice extends StatelessWidget {
  const _GateOffNotice({required this.gate});
  final EInvoiceGate gate;

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              key: const Key('einvoice_gate_off_notice'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(PhosphorIconsBold.invoice, size: 44, color: hint),
                const SizedBox(height: 12),
                Text(
                  tr('الفوترة الإلكترونية غير مفعّلة'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(eInvoiceGateReasonText(gate.reason),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: hint, height: 1.5)),
                const SizedBox(height: 8),
                Text(
                  tr('يفعّلها مدير النظام من الإعدادات ‹ الفوترة الإلكترونية: التفعيل.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: hint, fontSize: FontScale.caption),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
