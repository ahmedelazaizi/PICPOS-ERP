// كتالوجُ الأصناف المشترك: المجموعاتُ الفعليّةُ وحدَها بلا «الكل»، والأصنافُ تحت
// مجموعاتها، وزرُّ المجموعة ينقل إليها، والبحثُ في كلّ المجموعات.
//
// لا يعرف سياقَ البيع ولا سلّةَ له: يسلّم الصنفَ إلى [PosCatalog.onProductTap]،
// والشاشةُ تضيفه إلى سلّتها. يُمرَّر إلى `PosProductSelectionPanel.catalog`؛ تستعمله
// اليوم شاشةُ طلب الطاولة، ويصلح للبيع السريع بمعاملاته.
//
// كسول: القائمةُ تبدأ من المجموعة المختارة وتبني ما يظهر منها في الاتجاهين
// (`CustomScrollView.center`)، فلا تُقرأ أصنافُ مجموعةٍ لا تُعرَض.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/design_system/spacing.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../data/providers/pos_catalog_search_provider.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/entities/product_entity.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../widgets/category_icon_picker.dart';
import '../../logic/pos_catalog_rules.dart';
import '../../providers/pos_controller.dart';
import '../../providers/pos_unavailable_products.dart';
import '../pos_empty_catalog.dart';
import 'pos_catalog_card.dart';

export 'pos_catalog_card.dart'
    show PosCatalogCard, PosCatalogColors, posCatalogGridDelegate;

class PosCatalog extends ConsumerStatefulWidget {
  const PosCatalog({
    super.key,
    required this.onProductTap,
    required this.colors,
    required this.defaultGroupKey,
    this.groupCaptions = const {},
    this.priceOf,
    this.unitOf,
    this.stockOf,
    this.cornerOf,
  });

  final void Function(ProductEntity) onProductTap;
  final PosCatalogColors colors;

  /// مفتاحُ المجموعة الافتراضيّة لهذا السياق في إعدادات الجهاز.
  final String defaultGroupKey;

  /// `تصنيف ← سطرُ وصفٍ على بطاقات أصنافه` (محطّةُ التحضير في المطعم).
  final Map<int, String> groupCaptions;

  /// السعرُ المعروض؛ وإلا سعرُ بيع الصنف.
  final double Function(ProductEntity)? priceOf;

  /// إضافاتُ البطاقة الاختياريّة: اسمُ الوحدة، والكمّيةُ المتوفّرة (`null` = لا
  /// سطر)، وزرٌّ في الزاوية. بلا تمريرها تبقى البطاقةُ كما هي.
  final String? Function(ProductEntity)? unitOf;
  final double? Function(ProductEntity)? stockOf;
  final Widget? Function(ProductEntity)? cornerOf;

  @override
  ConsumerState<PosCatalog> createState() => _PosCatalogState();
}

class _PosCatalogState extends ConsumerState<PosCatalog> {
  static const _centerKey = ValueKey('catalog_center');

  final _scroll = ScrollController();
  int? _groupId;
  int? _defaultGroupId;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreDefault());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _restoreDefault() async {
    final int? id;
    try {
      id = (await SharedPreferences.getInstance())
          .getInt(widget.defaultGroupKey);
    } catch (e) {
      // تعذّرُ قراءة تفضيل الجهاز لا يعطّل الكتالوج: تبقى أوّلُ مجموعة.
      debugPrint('[PosCatalog] default group: $e');
      return;
    }
    if (mounted && id != null) {
      setState(() {
        _defaultGroupId = id;
        _groupId ??= id;
      });
    }
  }

  Future<void> _setDefault(int id) async {
    final next = _defaultGroupId == id ? null : id;
    setState(() => _defaultGroupId = next);
    final prefs = await SharedPreferences.getInstance();
    next == null
        ? await prefs.remove(widget.defaultGroupKey)
        : await prefs.setInt(widget.defaultGroupKey, next);
  }

  void _goTo(int id) {
    setState(() => _groupId = id);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _card(ProductEntity product, {IconData? icon, String? caption}) =>
      PosCatalogCard(
        product: product,
        price: widget.priceOf?.call(product) ?? product.salePrice,
        colors: widget.colors,
        icon: icon ?? PhosphorIconsBold.package,
        caption: caption,
        unit: widget.unitOf?.call(product),
        stock: widget.stockOf?.call(product),
        corner: widget.cornerOf?.call(product),
        onTap: () {
          widget.onProductTap(product);
          ref.read(posControllerProvider.notifier).setSearchQuery('');
        },
      );

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(visibleCategoriesProvider);
    final query = ref
        .watch(posControllerProvider.select((s) => s.searchQuery))
        .trim();
    if (query.isNotEmpty) return _results(query);

    final groups = posCatalogGroups(categories.value ?? const []);
    if (groups.isEmpty) {
      return categories.isLoading
          ? const Center(child: CircularProgressIndicator())
          : const PosEmptyCatalog();
    }
    final found = groups.indexWhere((g) => g.id == _groupId);
    final anchor = found < 0 ? 0 : found;
    Widget section(int index) => _GroupSection(
          key: ValueKey('catalog_group_${groups[index].id}'),
          group: groups[index],
          groups: groups,
          caption: widget.groupCaptions[groups[index].id],
          card: _card,
          grid: posCatalogGridDelegate(withStock: widget.stockOf != null),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _groupsRow(groups, groups[anchor].id),
        Expanded(
          child: CustomScrollView(
            controller: _scroll,
            center: _centerKey,
            slivers: [
              SliverList.builder(
                itemCount: anchor,
                itemBuilder: (_, i) => section(anchor - 1 - i),
              ),
              SliverList.builder(
                key: _centerKey,
                itemCount: groups.length - anchor,
                itemBuilder: (_, i) => section(anchor + i),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _groupsRow(List<Category> groups, int selected) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 4, 2),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final g in groups)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: _groupButton(g, g.id == selected),
                      ),
                  ],
                ),
              ),
            ),
            IconButton(
              key: const Key('catalog_group_default'),
              tooltip: _defaultGroupId == selected
                  ? tr('المجموعة الافتراضية على هذا الجهاز')
                  : tr('اجعلها المجموعة الافتراضية على هذا الجهاز'),
              color: context.picposText,
              icon: Icon(
                _defaultGroupId == selected
                    ? PhosphorIconsFill.pushPin
                    : PhosphorIconsBold.pushPin,
                size: IconScale.small,
              ),
              onPressed: () => _setDefault(selected),
            ),
          ],
        ),
      );

  Widget _groupButton(Category group, bool on) => OutlinedButton(
        key: Key('catalog_group_chip_${group.id}'),
        onPressed: () => _goTo(group.id),
        style: OutlinedButton.styleFrom(
          foregroundColor: on ? widget.colors.onSelected : context.picposText,
          backgroundColor: on ? widget.colors.selectedFill : context.picposCard,
          side: BorderSide(color: context.picposHairline),
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: GoogleFonts.cairo(
              fontSize: FontScale.bodySmall, fontWeight: FontWeight.w700),
        ),
        child: Text(trData(group.name)),
      );

  Widget _results(String query) {
    final found = ref.watch(posCatalogSearchProvider(query));
    final names = ref.watch(categoryNameMapProvider);
    final products = [
      for (final p in found.value ?? const <ProductEntity>[])
        if (posCatalogShows(p,
            searchHit: true,
            unavailable: ref.watch(posUnavailableProductsProvider)))
          p,
    ];
    if (found.value == null) {
      return Center(
        child: found.hasError
            ? Text(tr('خطأ: {e}', {'e': found.error}))
            : const CircularProgressIndicator(),
      );
    }
    if (products.isEmpty) {
      return Center(
        child: Text(
          tr('لا صنف يطابق «{p0}»', {'p0': query}),
          style: TextStyle(color: context.picposMuted),
        ),
      );
    }
    return GridView.builder(
      key: const Key('catalog_search_results'),
      padding: const EdgeInsets.all(Spacing.md),
      gridDelegate:
          posCatalogGridDelegate(withStock: widget.stockOf != null),
      itemCount: products.length,
      itemBuilder: (_, i) {
        final group = names[products[i].categoryId];
        return _card(
          products[i],
          caption: group == null ? null : trData(group),
        );
      },
    );
  }
}

class _GroupSection extends ConsumerStatefulWidget {
  const _GroupSection({
    super.key,
    required this.group,
    required this.groups,
    required this.caption,
    required this.card,
    required this.grid,
  });

  final Category group;
  final List<Category> groups;
  final String? caption;
  final Widget Function(ProductEntity, {IconData? icon, String? caption}) card;
  final SliverGridDelegate grid;

  @override
  ConsumerState<_GroupSection> createState() => _GroupSectionState();
}

class _GroupSectionState extends ConsumerState<_GroupSection> {
  static const _page = 40;
  int _limit = _page;

  @override
  Widget build(BuildContext context) {
    final loaded = ref
        .watch(posGridProductsProvider(
            (search: '', selectedCategoryId: widget.group.id)))
        .value;
    final products = posCatalogProductsOf(
      widget.group,
      widget.groups,
      loaded ?? const [],
      warehouseId: ref.watch(activeWarehouseIdProvider).asData?.value,
      unavailable: ref.watch(posUnavailableProductsProvider),
    );
    // مجموعةٌ بلا أصنافٍ لا عنوانَ لها، ويبقى زرُّها.
    if (loaded != null && products.isEmpty) return const SizedBox.shrink();
    final shown = products.take(_limit).toList();
    final icon = CategoryIconPicker.getIconData(widget.group.iconName);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                trData(widget.group.name),
                style: TextStyle(
                  fontSize: FontScale.body,
                  fontWeight: FontWeight.w800,
                  color: context.picposText,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                  child: Divider(height: 1, color: context.picposHairline)),
              const SizedBox(width: 10),
              Text(
                tr('{p0} أصناف', {'p0': products.length}),
                style: TextStyle(
                    fontSize: FontScale.micro, color: context.picposMuted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: widget.grid,
            itemCount: shown.length,
            itemBuilder: (_, i) =>
                widget.card(shown[i], icon: icon, caption: widget.caption),
          ),
          if (products.length > _limit)
            TextButton(
              onPressed: () => setState(() => _limit += _page),
              child: Text(tr('عرض المزيد ({p0})',
                  {'p0': products.length - _limit})),
            ),
        ],
      ),
    );
  }
}
