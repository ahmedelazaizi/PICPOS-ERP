// مؤشّرُ الحدّ الائتمانيّ «الحدّ / الرصيد / المتاح» بلونٍ: أخضرُ ضمن الحدّ،
// عنبريٌّ قريبٌ منه (≥80%)، أحمرُ متجاوزٌ، رماديٌّ «بلا حدّ».
// يُستعمل في منتقي العميل وترويسة فاتورة البيع/الشراء (مورّد) وغيرها.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/i18n/tr.dart';
import '../../core/navigation/screen_id.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/customer_picker_providers.dart';
import '../../data/providers/financial_figures_providers.dart';
import '../../domain/models/credit_limit_status.dart';

Color creditLimitColor(CreditLimitLevel l) => switch (l) {
  CreditLimitLevel.unlimited => Colors.blueGrey,
  CreditLimitLevel.within => AppColors.success,
  CreditLimitLevel.near => AppColors.warning,
  CreditLimitLevel.exceeded => AppColors.error,
};

class CreditLimitIndicator extends StatelessWidget {
  const CreditLimitIndicator({
    super.key,
    required this.status,
    this.showFigures = true,
    this.showBalance = true,
    this.compact = false,
    this.maxLines = 1,
  });

  final CreditLimitStatus status;

  final int maxLines;

  /// سطرٌ مضغوط (ترويسة الفاتورة): أرقامٌ بلا كسورٍ صفريّة وحشوٌ أصغر.
  final bool compact;

  /// alse ⇒ يُحذف «الرصيد» من النصّ (حين يعرضه السياقُ نفسُه بجواره).
  final bool showBalance;

  /// `false` ⇒ الحالةُ باللون والتسمية بلا أرقام (RPT-006).
  final bool showFigures;

  @override
  Widget build(BuildContext context) {
    final color = creditLimitColor(status.level);
    final d = AppConstants.decimalPlaces;
    String f(double v) => compact && v == v.roundToDouble()
        ? v.toStringAsFixed(0)
        : v.toStringAsFixed(d);
    final String text;
    if (status.isUnlimited) {
      text = tr('بلا حد');
    } else if (!showFigures) {
      text = switch (status.level) {
        CreditLimitLevel.exceeded => tr('تجاوز الحد الائتماني'),
        CreditLimitLevel.near => tr('قريب من الحد الائتماني'),
        _ => tr('ضمن الحد الائتماني'),
      };
    } else {
      text =
          '${tr('الحد')}: ${f(status.limit)} · '
          '${showBalance ? '${tr('الرصيد')}: ${f(status.exposure)} · ' : ''}'
          '${tr('المتاح')}: ${f(status.available!)}';
    }
    return Container(
      key: Key('credit_limit_${status.level.name}'),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: compact ? 0 : 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 10.5 : 11.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

/// المؤشّرُ لطرفٍ مسجَّل: يقرأ حدَّه ورصيدَه، و[pendingCredit] الجزءُ الآجل
/// من العملية الجارية (الإجماليُّ − المدفوع). يختفي لضيفٍ/طرفٍ غير موجود.
class PartyCreditLimitIndicator extends ConsumerWidget {
  const PartyCreditLimitIndicator({
    super.key,
    required this.partyId,
    this.pendingCredit = 0,
    this.isSupplier = false,
    this.showBalance = true,
  });

  final bool showBalance;
  final int? partyId;
  final double pendingCredit;
  final bool isSupplier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = partyId;
    if (id == null) return const SizedBox.shrink();
    final party = ref.watch(customerPickerPartyProvider(id)).value;
    if (party == null) return const SizedBox.shrink();
    final figures =
        ref
            .watch(
              screenFiguresVisibilityProvider(
                isSupplier ? ScreenId.suppliers : ScreenId.customers,
              ),
            )
            .value ??
        false;
    // RPT-006: بلا صلاحية الأرقام لا يظهر شيءٌ (لا لونٌ ولا تسمية).
    if (!figures) return const SizedBox.shrink();
    return CreditLimitIndicator(
      showBalance: showBalance,
      status: CreditLimitStatus.compute(
        limit: party.creditLimit,
        balance: party.balance,
        pendingCredit: pendingCredit,
      ),
    );
  }
}
