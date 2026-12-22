import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/permissions/stock_read_access.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/stock_read_scope_provider.dart';
import '../../../domain/entities/product_entity.dart';
import '../../picpos_shell/picpos_content_card.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';
import '../../screens/inventory/inventory_notifier.dart';
import 'stock_movements_table_picpos.dart';

/// تبويبُ «حركة الأصناف» في شاشة المخزون (مفصولٌ عن الشاشة لسقف حجم الملفات).
///
/// SEC-4: لا يُبنى إلا لمن يملك `stock_view` (تحرسه الشاشةُ)، والصفوفُ تُقصّ
/// على مستودعات نطاق المستخدم ([readableStockWarehouseIdsProvider]) — فمن لا
/// يرى مستودعاً لا ترى عينُه حركاتِه ولا تكلفتَها ولا رصيدَه بعدها.
class InventoryMovementsTabPicpos extends ConsumerStatefulWidget {
  const InventoryMovementsTabPicpos({super.key});

  @override
  ConsumerState<InventoryMovementsTabPicpos> createState() =>
      _InventoryMovementsTabPicposState();
}

class _InventoryMovementsTabPicposState
    extends ConsumerState<InventoryMovementsTabPicpos> {
  String? _selectedMovementType; // null = all types

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(inventoryNotifierProvider);
    final productsAsync = ref.watch(allProductsProvider);
    final readableAsync = ref.watch(readableStockWarehouseIdsProvider);
    final movementsAsync = ref.watch(
      state.selectedMovementProductId != null
          ? productMovementsProvider(state.selectedMovementProductId!)
          : stockMovementsProvider,
    );

    // Build maps from the products list
    final productNameMap = <int, String>{};
    final productCategoryMap = <int, int?>{};
    productsAsync.whenData((products) {
      for (var p in products) {
        productNameMap[p.id] = p.name;
        productCategoryMap[p.id] = p.categoryId;
      }
    });

    // النطاقُ لم يُحلّ بعدُ ⇒ لا صفوف (يفشل مقفولاً، لا «الكلّ» مؤقّتاً).
    final readable = readableAsync.value;
    final scopeReady = readableAsync.hasValue;

    return Column(
      children: [
        _buildMovementFilters(productsAsync),
        const SizedBox(height: 12),
        Expanded(
          child: PicPosContentCard(
            child: StockMovementsTablePicpos(
              productNameMap: productNameMap,
              movementsAsync: !scopeReady
                  ? (readableAsync.hasError
                        ? AsyncValue.error(
                            readableAsync.error!,
                            readableAsync.stackTrace ?? StackTrace.empty,
                          )
                        : const AsyncValue.loading())
                  : movementsAsync.when(
                      data: (list) {
                        var mapped = list
                            .where(
                              (m) => StockReadAccess.inScope(
                                readable,
                                m.warehouseId,
                              ),
                            )
                            .toList();

                        // Filter by warehouse if selected
                        if (state.selectedWarehouseId != null) {
                          mapped = mapped.where((m) => m.warehouseId == state.selectedWarehouseId).toList();
                        }

                        // Filter by movement type if selected
                        if (_selectedMovementType != null) {
                          mapped = mapped.where((m) => m.movementType == _selectedMovementType).toList();
                        }

                        // Filter by global search query (match product name)
                        if (state.searchQuery.isNotEmpty) {
                          final query = state.searchQuery.toLowerCase();
                          mapped = mapped.where((m) {
                            final name = productNameMap[m.productId]?.toLowerCase() ?? '';
                            return name.contains(query);
                          }).toList();
                        }

                        // Filter by selected category (match product's category)
                        if (state.selectedCategoryId != null) {
                          mapped = mapped.where((m) {
                            return productCategoryMap[m.productId] == state.selectedCategoryId;
                          }).toList();
                        }

                        return AsyncValue.data(mapped);
                      },
                      loading: () => const AsyncValue.loading(),
                      error: (e, s) => AsyncValue.error(e, s),
                    ),
              onNavigateToInvoice: _navigateToInvoice,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMovementFilters(AsyncValue<List<ProductEntity>> productsAsync) {
    final state = ref.watch(inventoryNotifierProvider);
    final selectedProductId = state.selectedMovementProductId;

    return Row(
      children: [
        // Product filter dropdown
        Expanded(
          flex: 3,
          child: productsAsync.when(
            data: (products) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selectedProductId != null ? AppColors.primary : context.picposHairline,
                  ),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int?>(
                    value: selectedProductId,
                    isExpanded: true,
                    hint:  Text(tr('كل الأصناف')),
                    items: [
                       DropdownMenuItem(value: null, child: Text(tr('كل الأصناف'))),
                      ...products.map(
                        (p) => DropdownMenuItem(
                          value: p.id,
                          child: Text(
                            p.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      ref.read(inventoryNotifierProvider.notifier).setMovementProduct(v);
                    },
                  ),
                ),
              );
            },
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
          ),
        ),
        const SizedBox(width: 12),

        // Movement type filter chips
        Expanded(
          flex: 5,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _movementTypeChip(null, tr('الكل'), PhosphorIconsBold.listBullets),
                const SizedBox(width: 6),
                _movementTypeChip('sale', tr('مبيعات'), PhosphorIconsBold.receipt),
                const SizedBox(width: 6),
                _movementTypeChip('purchase', tr('مشتريات'), PhosphorIconsBold.shoppingCart),
                const SizedBox(width: 6),
                _movementTypeChip('return', tr('مرتجع'), PhosphorIconsBold.arrowUDownLeft),
                const SizedBox(width: 6),
                _movementTypeChip('adjustment', tr('تسوية'), PhosphorIconsBold.faders),
                const SizedBox(width: 6),
                _movementTypeChip('waste', tr('هدر/تالف'), PhosphorIconsBold.trash),
                const SizedBox(width: 6),
                _movementTypeChip('damage', tr('تلف'), PhosphorIconsBold.warning),
                const SizedBox(width: 6),
                _movementTypeChip('transfer', tr('تحويل'), PhosphorIconsBold.arrowsLeftRight),
                const SizedBox(width: 6),
                _movementTypeChip('opening_stock', tr('رصيد افتتاحي'), PhosphorIconsBold.package),
              ],
            ),
          ),
        ),

        const SizedBox(width: 12),
        // Clear all filters button
        if (selectedProductId != null || _selectedMovementType != null)
          IconButton(
            onPressed: () {
              ref.read(inventoryNotifierProvider.notifier).setMovementProduct(null);
              setState(() => _selectedMovementType = null);
            },
            icon: const Icon(PhosphorIconsBold.x, size: IconScale.action),
            tooltip: tr('إزالة الفلاتر'),
            style: IconButton.styleFrom(
              backgroundColor: AppColors.error.withValues(alpha: 0.1),
              foregroundColor: AppColors.error,
            ),
          ),
      ],
    );
  }

  Widget _movementTypeChip(String? type, String label, IconData icon) {
    final isSelected = _selectedMovementType == type;
    return FilterChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: IconScale.compact, color: isSelected ? Colors.white : context.picposMuted),
          const SizedBox(width: 4),
          Text(label),
        ],
      ),
      selected: isSelected,
      onSelected: (_) {
        setState(() => _selectedMovementType = type);
      },
      selectedColor: AppColors.primary,
      checkmarkColor: Colors.white,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : context.picposMuted,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: FontScale.caption,
      ),
    );
  }

  void _navigateToInvoice(String type, int id) {
    // Standard implementation
  }
}
