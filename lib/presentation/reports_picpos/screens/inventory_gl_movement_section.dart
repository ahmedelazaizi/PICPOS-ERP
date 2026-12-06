import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/financial_utils.dart';

/// قسمُ «دفتر حركات المخزون» في حوار تسوية المخزون مع الأستاذ العام
/// (DEFECT-224).
///
/// ب-4 أضافت إلى `InventoryGlReconciliation` ثلاثة حقول تدخل في `isBalanced`
/// (`movementBookValue` و`movementVsGlDeltaMinor` و`unmeasurableMovementTypes`)
/// ولم يكن الحوار يعرضها، فقد يقول «يوجد فرق» وصفُّ «الفرق» صفر. هذا القسم
/// يعرضها ويشرح السبب حين لا يظهر الفرق في الصف القديم.
///
/// قيمٌ خالصة: لا يستورد `data/database` (حارس `presentation_db_import_guard`)،
/// ولا يحسب اتزاناً بنفسه: [isBalanced] و[ledgerVsValuationDeltaMinor] تُمرَّر
/// من الصنف كما هي.
class InventoryGlMovementSection extends StatelessWidget {
  const InventoryGlMovementSection({
    super.key,
    required this.movementBookValue,
    required this.movementVsGlDeltaMinor,
    required this.unmeasurableMovementTypes,
    required this.ledgerVsValuationDeltaMinor,
    required this.isBalanced,
  });

  final double movementBookValue;
  final int movementVsGlDeltaMinor;
  final List<String> unmeasurableMovementTypes;
  final int ledgerVsValuationDeltaMinor;
  final bool isBalanced;

  /// مفتاحُ لافتة الشرح (للاختبار).
  static const explanationKey = ValueKey('inventory-gl-zero-delta-explanation');

  /// «يوجد فرق» وصفُّ الفرق القديم صفر: السببُ في دفتر الحركات وحده.
  bool get explainsZeroDelta => !isBalanced && ledgerVsValuationDeltaMinor == 0;

  String _fmt(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final movementGap = FinancialUtils.fromMinorUnits(movementVsGlDeltaMinor);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Text(tr('دفتر حركات المخزون:'),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        _row(tr('قيمة دفتر الحركات (الكمية × تكلفة الحركة)'),
            _fmt(movementBookValue)),
        _row(tr('فرق دفتر الحركات عن الأستاذ'), _fmt(movementGap),
            color: movementVsGlDeltaMinor != 0 ? scheme.error : null),
        if (unmeasurableMovementTypes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              tr('أنواع حركات غير قابلة للقياس: {p0}',
                  {'p0': unmeasurableMovementTypes.join('، ')}),
              style: TextStyle(color: scheme.error),
            ),
          ),
        if (explainsZeroDelta)
          Container(
            key: explanationKey,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.08),
              border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('الفرق المعروض أعلاه صفر، ومع ذلك فالمطابقة غير متزنة:'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                if (movementVsGlDeltaMinor != 0)
                  Text(tr('دفتر الحركات لا يساوي رصيد الأستاذ (الفرق {p0}).',
                      {'p0': _fmt(movementGap)})),
                if (unmeasurableMovementTypes.isNotEmpty)
                  Text(tr(
                      'توجد حركات من أنواع لا يُعرف قيدها المحاسبي فلا تُقيَّم مقابل الأستاذ؛ تبقى المطابقة غير متزنة حتى تُعالَج.')),
              ],
            ),
          ),
      ],
    );
  }

  Widget _row(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text(label)),
          Text(value,
              style: TextStyle(fontWeight: FontWeight.bold, color: color)),
        ],
      ),
    );
  }
}
