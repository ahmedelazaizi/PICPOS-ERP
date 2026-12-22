// رسالةُ التحقق تحت الحقل + ملخّصُ **كلّ** أسباب تعطيل الاعتماد + نصُّ الخطأ
// المترجَم. الإشارةُ بالنصّ والأيقونة لا باللون وحده (قاعدة الشركة §02).
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';

/// رسالةٌ صغيرةٌ تحت الحقل.
class PicPosDocFieldNote extends StatelessWidget {
  const PicPosDocFieldNote({
    super.key,
    required this.text,
    required this.density,
  });

  final String text;
  final PicPosInvoiceDensity density;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(Icons.error_outline, size: IconScale.compact, color: AppColors.error),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: density.fieldLabel,
                      fontWeight: FontWeight.w700,
                      color: AppColors.error)),
            ),
          ],
        ),
      );
}

/// «لا يمكن الاعتماد بعد:» ثم **كلُّ** الأسباب، بجوار الزر المعطَّل.
class PicPosDocBlockersSummary extends StatelessWidget {
  const PicPosDocBlockersSummary({
    super.key,
    required this.reasons,
    required this.density,
  });

  final List<String> reasons;
  final PicPosInvoiceDensity density;

  @override
  Widget build(BuildContext context) {
    if (reasons.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('picpos_doc_blockers'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Wrap(
        spacing: 14,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(tr('لا يمكن الاعتماد بعد:'),
              style: TextStyle(
                  fontSize: density.fieldText,
                  fontWeight: FontWeight.w800,
                  color: AppColors.error)),
          for (final r in reasons)
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.close, size: 13, color: AppColors.error),
              const SizedBox(width: 3),
              Text(r,
                  style: TextStyle(
                      fontSize: density.fieldText,
                      fontWeight: FontWeight.w600)),
            ]),
        ],
      ),
    );
  }
}

/// نصٌّ مفهومٌ لخطأ المستودع بدل `'$e'` الخام.
String picposDocErrorText(Object e) {
  if (e is TimeoutException) {
    return tr('انتهت مهلة الاتصال. لم يُحفظ شيء، حاول مرة أخرى.');
  }
  return tr('تعذّر إكمال العملية. لم يُحفظ شيء، حاول مرة أخرى.');
}