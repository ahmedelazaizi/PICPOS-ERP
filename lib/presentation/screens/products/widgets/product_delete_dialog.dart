import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../data/providers/auth_providers.dart';
import '../../../../domain/entities/product_entity.dart';
import '../../../products/providers/products_controller.dart';
import '../../../../data/providers/repository_providers.dart';

class ProductDeleteDialog extends ConsumerStatefulWidget {
  final ProductEntity product;

  const ProductDeleteDialog({super.key, required this.product});

  @override
  ConsumerState<ProductDeleteDialog> createState() =>
      _ProductDeleteDialogState();
}

class _ProductDeleteDialogState extends ConsumerState<ProductDeleteDialog> {
  final confirmController = TextEditingController();

  /// Why the last attempt was refused; stays on screen until the dialog closes.
  String? _refusal;
  bool _busy = false;

  @override
  void dispose() {
    confirmController.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _refusal = null;
    });
    final deleted = await ref
        .read(productsControllerProvider.notifier)
        .deleteProduct(widget.product.id);
    if (!deleted) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _refusal = ref.read(productsControllerProvider).error ??
            tr('فشل حذف الصنف');
      });
      return;
    }
    try {
      final user = ref.read(authProvider).user;
      await ref.read(productRepositoryProvider).logActivity(
            userId: user?.id,
            userName: user?.displayName ?? tr('مجهول'),
            action: 'delete_product',
            entityId: widget.product.id,
            description: tr('حذف صنف: {p0}', {'p0': widget.product.name}),
          );
    } catch (e) {
      debugPrint('[ActivityLog] Error: $e');
    }
    if (!mounted) return;
    AppToast.show(context, tr('تم حذف الصنف'), type: ToastType.warning);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    // Imported names may carry edge spaces nobody can see to type.
    final canDelete = !_busy &&
        confirmController.text.trim() == widget.product.name.trim();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title:  Row(
          children: [
            const Icon(PhosphorIconsBold.warning, color: AppColors.error),
            const SizedBox(width: 8),
            Text(tr('⚠️ تحذير: حذف صنف')),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.error),
                  ),
                  child:  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(PhosphorIconsBold.warning, color: AppColors.error),
                          const SizedBox(width: 8),
                          Text(
                            tr('هذا الإجراء لا يمكن التراجع عنه!'),
                            style: const TextStyle(
                              color: AppColors.error,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        tr('حذف الصنف سيؤدي إلى:'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(tr('• اختفاء الصنف من شاشة الأصناف')),
                      Text(tr('• عدم ظهوره في البيع السريع')),
                      Text(tr('• الاحتفاظ ببيانات الفواتير السابقة')),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  tr('الصنف المراد حذفه: "{p0}"', {'p0': widget.product.name}),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                 Text(tr('للتأكيد، اكتب اسم الصنف بالضبط:')),
                const SizedBox(height: 8),
                TextField(
                  controller: confirmController,
                  decoration: InputDecoration(
                    hintText: widget.product.name,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    suffixIcon: canDelete
                        ? const Icon(
                            PhosphorIconsBold.checkCircle,
                            color: AppColors.success,
                          )
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                if (_refusal case final refusal?) ...[
                  const SizedBox(height: 12),
                  Text(
                    refusal,
                    key: const Key('product-delete-refusal'),
                    style: const TextStyle(
                      color: AppColors.error,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child:  Text(tr('إلغاء')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: canDelete ? AppColors.error : Colors.grey,
            ),
            key: const Key('product-delete-confirm'),
            onPressed: canDelete ? _delete : null,            // كان «حذف نهائي» — والديالوجُ نفسُه يقول فوقه «الاحتفاظ ببيانات
            // الفواتير السابقة». تناقضٌ يوهم بمحوٍ لا يقع، فيتردّد المشغّلُ
            // في إجراءٍ آمنٍ قابلٍ للاسترجاع من القاعدة.
            child:  Text(tr('🗑️ حذف الصنف')),
          ),
        ],
      ),
    );
  }
}
