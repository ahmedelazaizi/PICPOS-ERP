part of 'categories_picpos_screen.dart';

extension _CategoriesPicposScreenSectionsX on _CategoriesPicposScreenState {
  /// Reusable banner displayed at the top of both delete dialogs when the
  /// category has invoiced items on the operator's current branch.
  Widget? _branchInvoicedBanner(int branchInvoicedCount) {
    if (branchInvoicedCount <= 0) return null;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.12),
        border: Border.all(color: AppColors.warning),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(PhosphorIconsBold.warningCircle,
              color: AppColors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr('هذا التصنيف به أصناف عليها {branchInvoicedCount} حركة فاتورة على فرعك الحالي.\nالحذف ينتشر لكل الفروع — تأكد قبل المتابعة.', {'branchInvoicedCount': branchInvoicedCount}),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
