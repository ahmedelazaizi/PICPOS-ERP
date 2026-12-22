// عنوانُ المستند وشارةُ حالته وشاراتُه الإضافية، ولافتةُ سبب الإلغاء (قراءةٌ
// فقط) — مشتركةٌ بين طلب البيع وعرض السعر.
import 'package:flutter/material.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../picpos_shell/picpos_surface.dart';

class PicPosDocTitleRow extends StatelessWidget {
  const PicPosDocTitleRow({
    super.key,
    required this.title,
    required this.status,
    required this.statusKey,
    required this.density,
    this.badges = const [],
  });

  final String title;
  final String status;
  final Key statusKey;
  final PicPosInvoiceDensity density;
  final List<Widget> badges;

  @override
  Widget build(BuildContext context) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 4,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: density.grandTotal + 3,
                  fontWeight: FontWeight.w800)),
          Container(
            key: statusKey,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: context.picposField,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(status,
                style: TextStyle(
                    fontSize: density.fieldLabel,
                    fontWeight: FontWeight.w700)),
          ),
          ...badges,
        ],
      );
}

/// لافتةُ «ملغى» مع السبب (للقراءة فقط).
class PicPosDocCancelBanner extends StatelessWidget {
  const PicPosDocCancelBanner({
    super.key,
    required this.reason,
    required this.density,
  });

  final String? reason;
  final PicPosInvoiceDensity density;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: .08),
          border: Border.all(color: AppColors.error.withValues(alpha: .4)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(children: [
          const Icon(Icons.block, size: IconScale.small, color: AppColors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${tr('المستند ملغى — قراءة فقط.')} '
              '${tr('سبب الإلغاء')}: '
              '${(reason ?? '').trim().isEmpty ? '—' : reason!.trim()}',
              style: TextStyle(
                  fontSize: density.fieldText, fontWeight: FontWeight.w700),
            ),
          ),
        ]),
      );
}