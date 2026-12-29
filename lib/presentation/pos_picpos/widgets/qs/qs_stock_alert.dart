// تعارضُ المخزون قبل اعتماد الفاتورة: الصنف، والمطلوب، والمتوفّر في المستودع
// الفعّال، والإجراءُ وفق سياسة البيع بالسالب الفعليّة.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/number_utils.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/entities/cart_item_entity.dart';
import '../../../../domain/entities/cart_meals.dart';
import '../../../../domain/entities/product_entity.dart';
import '../../../pos/providers/cart_controller.dart';
import '../picpos_pos_text.dart';
import 'qs_tokens.dart';

/// رصيدُ الصنف في المستودع الفعّال. `ProductEntity.currentStock` إجماليُّ كلِّ
/// المستودعات، فلا يُستعمل إلّا حين لا أرصدةَ مستودعاتٍ أصلاً.
double qsAvailableStock(Map<int, double>? warehouse, ProductEntity product) =>
    warehouse == null || warehouse.isEmpty
        ? product.currentStock
        : (warehouse[product.id] ?? 0);

/// أرصدةُ المستودع الفعّال، أو `null` قبل قراءتها.
final qsWarehouseStockProvider =
    Provider.autoDispose<Map<int, double>?>((ref) {
  final id = ref.watch(activeWarehouseIdProvider).asData?.value;
  if (id == null) return null;
  return ref.watch(warehouseStockMapProvider(id)).asData?.value;
});

final _qsProductProvider = FutureProvider.autoDispose
    .family<ProductEntity?, int>((ref, id) =>
        ref.watch(productRepositoryProvider).getProductById(id));

class QsShortage {
  const QsShortage({
    required this.productId,
    required this.index,
    required this.name,
    required this.required,
    required this.available,
    required this.negativeAllowed,
  });

  final int productId;

  /// أوّلُ سطرٍ للصنف في السلّة.
  final int index;
  final String name;

  /// بوحدة الأساس، مجموعُ أسطر الصنف.
  final double required;
  final double available;
  final bool negativeAllowed;
}

final qsStockShortagesProvider = Provider.autoDispose<List<QsShortage>>((ref) {
  final items = ref.watch(cartControllerProvider.select((s) => s.items));
  if (items.isEmpty) return const [];
  final stock = ref.watch(qsWarehouseStockProvider);
  if (stock == null) return const [];
  final allowAll = ref.watch(enableNegativeSalesProvider).value ?? false;
  final needed = <int, double>{};
  final first = <int, int>{};
  final names = <int, String>{};
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    if (item.itemType == CartItemType.returned) continue;
    needed[item.productId] =
        (needed[item.productId] ?? 0) + item.stockQuantity;
    // المكوّنُ الناقصُ يُراجَع على سطر وجبته.
    first.putIfAbsent(item.productId, () => mealSpan(items, i).start);
    names.putIfAbsent(item.productId, () => item.productName);
  }
  final shortages = <QsShortage>[];
  for (final entry in needed.entries) {
    final product = ref.watch(_qsProductProvider(entry.key)).asData?.value;
    if (product == null || !product.trackInventory) continue;
    final available = qsAvailableStock(stock, product);
    if (entry.value <= available + 1e-9) continue;
    shortages.add(QsShortage(
      productId: entry.key,
      index: first[entry.key]!,
      name: names[entry.key]!,
      required: entry.value,
      available: available,
      negativeAllowed: allowAll || product.allowNegativeSale,
    ));
  }
  return shortages;
});

/// شريطُ التنبيه تحت الجدول؛ «مراجعة» تحدّد سطرَ أوّلِ صنفٍ ناقص.
class QsStockAlert extends StatelessWidget {
  const QsStockAlert(
      {super.key, required this.shortages, required this.onReview});

  final List<QsShortage> shortages;
  final ValueChanged<int> onReview;

  @override
  Widget build(BuildContext context) {
    final first = shortages.first;
    final qs = QsTokens.of(context);
    final ink = PicPosText.readableOn(context, AppColors.warning);
    final action = first.negativeAllowed
        ? tr('البيع بالسالب مسموح حسب سياسة المخزون.')
        : tr('سياسة المخزون تمنع البيع بالسالب: قلّل الكمية أو أزل السطر قبل الدفع.');
    final detail = tr('{name}: المطلوب {required}، المتوفر {available}.', {
      'name': first.name,
      'required': NumberUtils.formatQuantity(first.required),
      'available': NumberUtils.formatQuantity(first.available),
    });
    final others = shortages.length > 1
        ? ' ${tr('(و{p0} أصناف أخرى)', {'p0': shortages.length - 1})}'
        : '';
    return Container(
      key: const Key('qs_stock_alert'),
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: qs.amber.withValues(alpha: 0.10),
        border: Border.all(color: qs.amber.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(PhosphorIconsBold.warning, size: IconScale.small, color: ink),
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: '$detail$others $action',
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$detail$others',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PicPosText.v(context, 12, color: ink)),
                  Text(action,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PicPosText.l(context, 11, color: ink)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            key: const Key('qs_stock_review'),
            onPressed: () => onReview(first.index),
            style: OutlinedButton.styleFrom(
              foregroundColor: ink,
              side: BorderSide(color: qs.amber),
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(tr('مراجعة')),
          ),
        ],
      ),
    );
  }
}
