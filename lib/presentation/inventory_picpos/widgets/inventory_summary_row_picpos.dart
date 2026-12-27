import 'package:picpos_erp/core/i18n/tr.dart';
// ملخّصُ المخزون بهويّة PicPos — **فوركٌ بقرار المالك 2026-08-22**.
//
// المصدر: `screens/inventory/widgets/inventory_summary_row.dart`، ويبقى بلا
// مساسٍ لشاشة UralCash. في ترتيب B أسطرٌ دفترية أسفلَ عمود الفلاتر، وعدّاداتُ
// الصفحة (`invKpis`) تُرسم في الشاشة نفسِها.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../data/providers/inventory_providers.dart';
import '../../../data/providers/financial_figures_providers.dart';
import '../../../core/constants/app_constants.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';

class InventorySummaryRowPicpos extends ConsumerWidget {
  const InventorySummaryRowPicpos({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Spec 136 ISS-9 — totals come from a cheap SQL aggregate, not from
    // mapping the whole product catalog (which caused a 762ms stall).
    final summaryAsync = ref.watch(inventorySummaryProvider);
    return summaryAsync.when(
      data: (s) {
        // AUTHZ-009: valuation is cost-derived.
        final canSeeFigures = ref.watch(inventoryCostVisibilityProvider).value ?? false;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _line(context, tr('إجمالي الأصناف'), '${s.activeCount}'),
            _line(
              context,
              tr('تنبيهات انخفاض المخزون'),
              '${s.lowStockCount}',
              tone: s.lowStockCount > 0 ? PicPosTone.warn : null,
            ),
            _line(
              context,
              tr('إجمالي قيمة المخزون'),
              canSeeFigures
                  ? '${s.totalValue.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}'
                  : '—',
            ),
          ],
        );
      },
      loading: () => const PicPosSkeleton(rows: 3, rowHeight: 20),
      error: (_, _) => const SizedBox.shrink(),
    );
  }

  /// سطرٌ دفتريّ في عمودٍ ضيّق: القيمةُ تأخذ عرضَها كاملاً والتسميةُ هي التي
  /// تُقصّ — `PicPosLedgerLines` لا تقصّ التسميةَ فتفيض.
  Widget _line(BuildContext context, String label, String value,
          {PicPosTone? tone}) =>
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 28),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: FontScale.caption,
                  fontWeight: FontWeight.w600,
                  color: context.picposMuted,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: FontScale.bodySmall,
                fontWeight: FontWeight.w700,
                color: tone == null
                    ? context.picposText
                    : context.picposInk(tone),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
}
