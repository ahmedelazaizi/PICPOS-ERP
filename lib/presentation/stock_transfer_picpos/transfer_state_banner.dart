import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/theme/app_colors.dart';

/// ما يحدث لسند التحويل في حالته الحالية: ما بعده، وأثره على المخزون.
class TransferStateInfo {
  const TransferStateInfo(this.next, this.stockEffect, {this.warn = false});
  final String next;
  final String stockEffect;
  final bool warn;
}

/// قاعدةُ الأثر على المخزون لكلّ حالة (قرار المالك: لا خصمَ قبل الإرسال):
/// طلب/معتمد = لا أثر · قيد الطريق = خُصم من المصدر · استلام = أُضيف للوجهة.
TransferStateInfo transferStateInfo(String state) => switch (state) {
      'draft' || 'requested' => TransferStateInfo(
          tr('بانتظار الاعتماد، ثم الإرسال من المستودع المصدر.'),
          tr('لا أثر على المخزون بعد.'),
        ),
      'approved' => TransferStateInfo(
          tr('اضغط «إرسال» لخصم الكمية من المصدر وجعلها قيد الطريق.'),
          tr('لا أثر على المخزون بعد.'),
        ),
      'in_transit' => TransferStateInfo(
          tr('اضغط «استلام» عند وصول البضاعة لإضافتها إلى مستودع الوجهة.'),
          tr('خُصمت الكمية من المستودع المصدر — وهي الآن «قيد الطريق» ولم تدخل الوجهة.'),
          warn: true,
        ),
      'received' => TransferStateInfo(
          tr('يمكن إغلاق السند.'),
          tr('أُضيفت الكمية إلى مستودع الوجهة.'),
        ),
      'received_short' => TransferStateInfo(
          tr('سوِّ الكمية الناقصة (إعادتها للمصدر أو تحميلها كخسارة).'),
          tr('أُضيف المستلم فقط؛ الناقص يبقى قيد الطريق حتى التسوية.'),
          warn: true,
        ),
      'closed' => TransferStateInfo(tr('سندٌ مغلق.'), tr('اكتمل أثر المخزون.')),
      'rejected' || 'cancelled' => TransferStateInfo(
          tr('لن يُنفَّذ هذا التحويل.'),
          tr('لم يتحرّك أي مخزون.'),
        ),
      'legacy_done' => TransferStateInfo(
          tr('تحويلٌ فوريٌّ منفَّذ (بدون دورة موافقة).'),
          tr('خُصمت الكمية من المصدر وأُضيفت إلى الوجهة في الحال.'),
        ),
      _ => const TransferStateInfo('', ''),
    };

class TransferStateBanner extends StatelessWidget {
  const TransferStateBanner({super.key, required this.state});
  final String state;

  @override
  Widget build(BuildContext context) {
    final info = transferStateInfo(state);
    if (info.next.isEmpty) return const SizedBox.shrink();
    final color = info.warn ? AppColors.warning : Theme.of(context).colorScheme.primary;
    return Container(
      key: const ValueKey('transfer-state-banner'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        border: Border.all(color: color.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${tr('أثر المخزون')}: ${info.stockEffect}', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text('${tr('الخطوة التالية')}: ${info.next}'),
      ]),
    );
  }
}
