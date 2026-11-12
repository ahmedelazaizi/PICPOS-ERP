import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/entities/product_entity.dart';
import '../../../domain/models/item_card_data.dart';
import '../../picpos_shell/picpos_content_card.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../widgets/permission_guard.dart';
import '../providers/item_card_providers.dart';
import '../widgets/item_card_tabs.dart';

/// «بطاقة الصنف» — منتقي صنفٍ (بالاسم أو الكود أو الباركود) ثم رأسٌ للقراءة
/// فقط وثمانية تبويبات كلُّها من بيانات موجودة. لا كتابةَ هنا.
class ItemCardPicposScreen extends ConsumerStatefulWidget {
  const ItemCardPicposScreen({super.key, this.productId});

  /// صنفٌ محدَّدٌ مسبقاً (اختياريّ).
  final int? productId;

  @override
  ConsumerState<ItemCardPicposScreen> createState() =>
      _ItemCardPicposScreenState();
}

class _ItemCardPicposScreenState extends ConsumerState<ItemCardPicposScreen> {
  final _search = TextEditingController();
  int? _productId;

  @override
  void initState() {
    super.initState();
    _productId = widget.productId;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ProductEntity> _matches(List<ProductEntity> all) {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return [
      for (final p in all)
        if (p.name.toLowerCase().contains(q) ||
            p.code.toLowerCase().contains(q) ||
            (p.barcode ?? '').toLowerCase().contains(q))
          p,
    ].take(8).toList();
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(allProductsProvider).value ?? const <ProductEntity>[];
    final matches = _matches(all);
    return PicPosScreenScaffold(
      title: tr('بطاقة الصنف'),
      subtitle: tr('نظرة شاملة على الصنف'),
      icon: PhosphorIconsBold.identificationCard,
      body: PermissionGuard(
        permission: PermissionCodes.inventoryView,
        fallback: PicPosEmptyState(
          icon: PhosphorIconsBold.lockKey,
          title: tr('لا تملك صلاحية عرض المخزون'),
          hint: tr('اطلب من المسؤول منحك صلاحية «عرض المخزون»'),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 420,
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  labelText: tr('ابحث بالاسم أو الباركود'),
                  prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (matches.isNotEmpty)
              PicPosContentCard(
                padding: const EdgeInsets.all(4),
                child: Column(
                  children: [
                    for (final p in matches)
                      ListTile(
                        key: ValueKey('item-pick-${p.id}'),
                        dense: true,
                        title: Text(trData(p.name)),
                        subtitle: Text(
                          [
                            p.code,
                            if ((p.barcode ?? '').isNotEmpty) p.barcode!,
                          ].join(' · '),
                        ),
                        onTap: () => setState(() {
                          _productId = p.id;
                          _search.clear();
                        }),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Expanded(
              child: _productId == null
                  ? PicPosEmptyState(
                      icon: PhosphorIconsBold.magnifyingGlass,
                      title: tr('اختر صنفاً لعرض بطاقته'),
                    )
                  : _CardBody(productId: _productId!),
            ),
          ],
        ),
      ),
    );
  }
}

class _CardBody extends ConsumerWidget {
  const _CardBody({required this.productId});

  final int productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(itemCardDataProvider(productId));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (data) => data == null
          ? PicPosEmptyState(
              icon: PhosphorIconsBold.package,
              title: tr('الصنف غير موجود'),
            )
          : _Loaded(data: data),
    );
  }
}

class _Loaded extends StatelessWidget {
  const _Loaded({required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context) {
    final p = data.product;
    final tabs = <(String, Widget)>[
      (tr('نظرة عامة'), ItemOverviewTab(data: data)),
      (tr('المستودعات'), ItemWarehousesTab(data: data)),
      (tr('التسعير'), ItemPricingTab(data: data)),
      (tr('الحركة'), ItemMovementsTab(productId: p.id)),
      (tr('الإعدادات'), ItemSettingsTab(data: data)),
      (tr('الهوية والوحدات والفروع'), ItemIdentityTab(data: data)),
      (tr('الملفات والمحاسبة'), ItemFilesTab(data: data)),
      (tr('مواقع المخزون'), ItemLocationsTab(data: data)),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PicPosContentCard(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 24,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  trData(p.name),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text('${tr('الكود')}: ${p.code}'),
                Text('${tr('التصنيف')}: ${p.categoryName ?? '—'}'),
                Text('${tr('الوحدة')}: ${data.unitName ?? '—'}'),
                Text('${tr('الباركود')}: ${p.barcode ?? '—'}'),
                Text(
                  '${tr('سعر البيع')}: ${p.salePrice.toStringAsFixed(2)}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${tr('إجمالي المخزون')}: ${data.stockTotal.toStringAsFixed(2)}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final t in tabs) Tab(text: t.$1)],
          ),
          Expanded(
            child: PicPosContentCard(
              padding: const EdgeInsets.all(14),
              child: TabBarView(children: [for (final t in tabs) t.$2]),
            ),
          ),
        ],
      ),
    );
  }
}
