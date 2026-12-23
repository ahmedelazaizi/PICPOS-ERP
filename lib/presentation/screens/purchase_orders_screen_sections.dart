part of 'purchase_orders_screen.dart';

extension _PurchaseOrdersScreenSectionsX on _PurchaseOrdersScreenState {
  Widget _buildEmptyState(BuildContext context, PurchaseOrdersRepository poRepo, IPartiesRepository partiesRepo, IBranchRepository branchRepo) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PhosphorIconsBold.clipboardText, size: IconScale.illustrationLarge, color: context.picposMuted),
          const SizedBox(height: 16),
          Text(tr('لا توجد أوامر شراء'), style: GoogleFonts.cairo(fontSize: FontScale.title, color: context.picposMuted)),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: () => _showCreatePODialog(context, poRepo, partiesRepo, branchRepo),
            icon: const Icon(PhosphorIconsBold.plus, size: IconScale.small),
            label: Text(tr('إنشاء أمر شراء'), style: GoogleFonts.cairo()),
          ),
        ],
      ),
    );
  }
}
