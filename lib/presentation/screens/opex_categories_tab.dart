part of 'operational_expenses_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// TAB 1: EXPENSE CATEGORIES — فئات المصروفات
// ═══════════════════════════════════════════════════════════════════════════

class _CategoriesTab extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(expenseCategoriesProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCategoryDialog(context, ref),
        icon: const Icon(Icons.add),
        label:  Text(tr('فئة جديدة')),
        backgroundColor: AppColors.primary,
      ),
      body: categoriesAsync.when(
        data: (categories) {
          if (categories.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(PhosphorIconsBold.folder,
                      size: IconScale.illustrationLarge, color: context.picposMuted.withValues(alpha: 0.3)),
                  const SizedBox(height: 16),
                   Text(tr('لا توجد فئات مصروفات بعد'),
                      style: TextStyle(color: context.picposMuted, fontSize: FontScale.title)),
                  const SizedBox(height: 8),
                   Text(tr('أضف فئات مثل: إيجار، رواتب، كهرباء، صيانة'),
                      style: TextStyle(color: context.picposMuted, fontSize: FontScale.bodySmall)),
                ],
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: categories.length,
            itemBuilder: (context, index) =>
                _CategoryCard(category: categories[index]),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(tr('خطأ: {e}', {'e': e}))),
      ),
    );
  }

  void _showCategoryDialog(BuildContext context, WidgetRef ref,
      {OpExpenseCategoryData? existing}) {
    showDialog(
      context: context,
      builder: (context) => OpexCategoryEditDialog(existing: existing),
    );
  }
}

class _CategoryCard extends ConsumerWidget {
  final OpExpenseCategoryData category;
  const _CategoryCard({required this.category});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final typeLabels = {
      'direct': tr('مباشرة'),
      'indirect': tr('غير مباشرة'),
      'fixed': tr('ثابتة'),
      'variable': tr('متغيرة'),
    };
    final allocationLabels = {
      'per_unit': tr('لكل وحدة'),
      'per_hour': tr('بالساعة'),
      'per_order': tr('لكل أمر'),
      'fixed_monthly': tr('شهري ثابت'),
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: category.isProductionRelated
                ? Colors.blue.withValues(alpha: 0.2)
                : Colors.grey.withValues(alpha: 0.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: category.isProductionRelated
                  ? Colors.blue.withValues(alpha: 0.1)
                  : Colors.grey.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              category.isProductionRelated
                  ? PhosphorIconsBold.factory
                  : PhosphorIconsBold.buildings,
              color: category.isProductionRelated ? Colors.blue : Colors.grey,
              size: IconScale.medium,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(category.name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: FontScale.body)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  children: [
                    _chip(typeLabels[category.type] ?? category.type,
                        Colors.purple),
                    _chip(
                        allocationLabels[category.allocationMethod] ??
                            category.allocationMethod,
                        Colors.teal),
                    if (category.isProductionRelated)
                      _chip(tr('إنتاج'), Colors.blue),
                    if (!category.isActive) _chip(tr('معطلة'), AppColors.error),
                  ],
                ),
              ],
            ),
          ),
          if (category.defaultRate > 0)
            Text(
              '${category.defaultRate.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}',
              style: const TextStyle(
                  fontSize: FontScale.bodySmall,
                  fontWeight: FontWeight.w600,
                  color: Colors.orange),
            ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: () {
              // Find parent and call edit with existing data
              final parent = context
                  .findAncestorWidgetOfExactType<_CategoriesTab>();
              parent?._showCategoryDialog(context, ref, existing: category);
            },
            icon: const Icon(PhosphorIconsBold.pencil, size: IconScale.action),
            color: context.picposMuted,
          ),
          IconButton(
            onPressed: () => _confirmDelete(context, ref),
            icon: const Icon(PhosphorIconsBold.trash, size: IconScale.action),
            color: AppColors.error,
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title:  Text(tr('حذف الفئة')),
          content: Text(tr('هل أنت متأكد من حذف فئة "{p0}"؟', {'p0': category.name})),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child:  Text(tr('إلغاء')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () => Navigator.pop(ctx, true),
              child:  Text(tr('حذف'), style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      try {
        final repo = ref.read(manufacturingRepositoryProvider);
        await repo.deleteExpenseCategory(category.id);
        ref.invalidate(expenseCategoriesProvider);
        if (context.mounted) {
          AppToast.show(context, tr('تم حذف الفئة بنجاح'), type: ToastType.success);
        }
      } catch (e) {
        if (context.mounted) {
          AppToast.show(context, tr('خطأ في الحذف: {e}', {'e': e}), type: ToastType.error);
        }
      }
    }
  }

  Widget _chip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text,
          style:
              TextStyle(fontSize: FontScale.micro, color: color, fontWeight: FontWeight.w600)),
    );
  }
}
