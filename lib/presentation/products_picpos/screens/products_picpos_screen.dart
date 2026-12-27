import 'package:picpos_erp/core/i18n/tr.dart';
// ignore_for_file: avoid_dynamic_calls
// (نفس product_search_header.dart — excelServiceProvider نوعه dynamic في هذا الريبو،
//  فاستدعاء export/import عليه dynamic call مقصود ومكتوم في المصدر الأصلي أيضاً.)
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/widgets/app_shortcuts.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/providers.dart';
import '../../products/providers/products_controller.dart';
import '../../screens/units_management_screen.dart';
// جدولُ الأصناف صار فوركاً في PicPos (قرارُ المالك 2026-08-22) — شاشةُ
// UralCash تبقى على `screens/products/widgets/products_table.dart` بلا مساس.
// وشريطُ الإجراءات الجماعيّة **لم يُفرَك**: لم يطلب التصميمُ تغييرَه.
import '../widgets/products_table_picpos.dart';
import '../../screens/products/widgets/products_bulk_action_bar.dart';
import '../../../domain/models/picpos_product_view.dart';
import '../../widgets/dialogs/add_product_dialog.dart';
import '../../widgets/dialogs/import_result_feedback.dart';
import '../../widgets/dialogs/product_import_progress_dialog.dart';
import '../../widgets/export_figures_gate.dart';
import '../../widgets/permission_guard.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../widgets/picpos_category_picker.dart';

/// شاشة الأصناف بهوية PicPos (التصميم B · قائمة + لوحة الصنف المختار). لا تعيد
/// بناء أي منطق: البحث/الباجينيشن عبر productsControllerProvider، والإجراءات
/// الجماعية نفس widget UralCash، وأزرار الهيدر تنادي نفس الخدمات.
class ProductsPicposScreen extends ConsumerStatefulWidget {
  const ProductsPicposScreen({super.key});
  @override
  ConsumerState<ProductsPicposScreen> createState() => _ProductsPicposScreenState();
}

class _ProductsPicposScreenState extends ConsumerState<ProductsPicposScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _scrollController = ScrollController();
  bool _loadInFlight = false;

  /// الصنفُ الذي نُقر صفُّه؛ وإلى أن يُنقر صفٌّ تعرض اللوحةُ الأول.
  int? _focusedId;

  /// دونه لا يتّسع الهيدرُ للبحث مع أزراره، فينتقل البحثُ فوق القائمة.
  static const double _headerSearchFrom = 1200;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  // نفس شرط الباجينيشن في شاشة UralCash (products_screen.dart:92) — نداء نفس الـ notifier.
  void _onScroll() {
    if (_loadInFlight) return;
    if (_scrollController.position.pixels <
        _scrollController.position.maxScrollExtent - 200) {
      return;
    }
    _loadInFlight = true;
    Future(() async {
      try {
        await ref.read(productsControllerProvider.notifier).loadNextPage();
      } finally {
        _loadInFlight = false;
      }
    });
  }

  Future<void> _addProduct() async {
    // ⚠️ الفحصُ في **الدالّة** لا في الزرّ وحدَه: `AppShortcuts(onNew:)` أدناه
    // يستدعيها بـ**F5** فيتخطّى `PermissionGuard` الملفوفَ حول الزرّ كلياً.
    // (مقيسٌ 2026-08-13 — ونفسُ النمط في المشتريات وفواتير البيع.)
    //
    // ولا يُسأل المسؤولُ مرّتين: `ensurePermission` تستهلك موافقةَ الحارس من
    // `ManagerApprovalCache`.
    if (!await ensurePermission(ref, context, PermissionCodes.productsAdd,
        actionName: tr('إضافة صنف'))) {
      return;
    }
    if (!mounted) return;
    final result = await AddProductDialog.show(context);
    if (result != null) {
      await ref.read(productsControllerProvider.notifier).loadNextPage(isRefresh: true);
    }
  }

  Future<void> _exportProducts() async {
    if (!await ensureProductExportFigures(ref, context)) return;
    final path = await ref.read(excelServiceProvider).exportProductsTemplate();
    if (path != null && mounted) {
      AppToast.show(context, tr('تم تصدير النموذج: {path}', {'path': path}), type: ToastType.success);
    }
  }

  Future<void> _importProducts() async {
    final result = await showProductImportProgress(context, ref.read(excelServiceProvider) as Object);
    if (!mounted || result == null) return;
    await showImportResultFeedback(context, result);
    if (result.success) {
      ref.invalidate(allProductsProvider);
      ref.invalidate(posGridProductsProvider);
      ref.invalidate(visibleCategoriesProvider);
      ref.read(productsControllerProvider.notifier).loadNextPage(isRefresh: true);
    }
  }

  Future<void> _pickCategory() async {
    final cats = ref.read(visibleCategoriesProvider).value ?? const [];
    final selectedId = ref.read(productsControllerProvider).selectedCategoryId;
    final picked = await PicPosCategoryPicker.show(context,
        categories: cats, selectedId: selectedId);
    if (picked != null && mounted) {
      ref.read(productsControllerProvider.notifier).setCategoryFilter(picked.$2?.id);
    }
  }

  /// سطرُ العدّادات فوق القائمة — `prodKpis` في التصميم.
  ///
  /// ⚠️ **على الصفحة المحمَّلة لا على الجدول كلِّه.** الشاشةُ مُصفَّحةٌ
  /// (`loadNextPage`)، فما في `state.items` شريحةٌ لا الكلّ — والتسمياتُ تقول
  /// «في الصفحة» صراحةً. عدٌّ إجماليٌّ صادقٌ يحتاج `COUNT(*)` في SQL وهو بندٌ
  /// مستقلّ، وكتابةُ «إجمالي الأصناف» فوق عدّادِ شريحةٍ كانت ستكذب.
  Widget _buildStats() {
    final items = ref.watch(productsControllerProvider.select((s) => s.items));
    final kpis = PicPosProductKpis.from([
      for (final p in items)
        (
          salePrice: p.salePrice,
          costPrice: p.costPrice,
          currentStock: p.currentStock,
          minStock: p.minStock,
          trackInventory: p.trackInventory,
          isActive: p.isActive,
        ),
    ]);

    return Text(
      [
        '${tr('أصناف في الصفحة')} ${kpis.loaded}',
        '${tr('نشط في الصفحة')} ${kpis.active}',
        '${tr('تحت الحد الأدنى')} ${kpis.belowMinStock}',
        '${tr('بلا تكلفة مسجّلة')} ${kpis.missingCost}',
      ].join(' · '),
      style: TextStyle(
        fontSize: FontScale.caption,
        fontWeight: FontWeight.w600,
        color: context.picposMuted,
      ),
    );
  }

  Widget _buildSearch() => TextField(
    controller: _searchController,
    focusNode: _searchFocusNode,
    onChanged: (v) =>
        ref.read(productsControllerProvider.notifier).setSearchQuery(v),
    decoration: InputDecoration(
      hintText: tr('البحث عن صنف...'),
      prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.action),
    ),
  );

  List<Widget> _buildHeaderActions() => [
    PermissionGuard(
      permission: PermissionCodes.productsImport,
      allowManagerOverride: true,
      actionName: tr('استيراد أصناف'),
      child: OutlinedButton.icon(
        onPressed: _importProducts,
        icon: const Icon(PhosphorIconsBold.fileArrowDown, size: IconScale.action),
        label:  Text(tr('استيراد')),
      ),
    ),
    const SizedBox(width: 8),
    PermissionGuard(
      permission: PermissionCodes.productsExport,
      allowManagerOverride: true,
      actionName: tr('تصدير الأصناف'),
      child: OutlinedButton.icon(
        onPressed: _exportProducts,
        icon: const Icon(PhosphorIconsBold.fileArrowUp, size: IconScale.action),
        label:  Text(tr('تصدير')),
      ),
    ),
    const SizedBox(width: 8),
    OutlinedButton.icon(
      onPressed: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => const UnitsManagementScreen())),
      icon: const Icon(PhosphorIconsBold.ruler, size: IconScale.action),
      label:  Text(tr('وحدات القياس')),
    ),
    const SizedBox(width: 8),
    PermissionGuard(
      permission: PermissionCodes.productsAdd,
      allowManagerOverride: true,
      actionName: tr('إضافة صنف جديد'),
      child: ElevatedButton.icon(
        onPressed: _addProduct,
        icon: const Icon(PhosphorIconsBold.plus, size: IconScale.action),
        label:  Text(tr('إضافة صنف')),
      ),
    ),
  ];

  Widget _buildList({
    required String categoryLabel,
    required bool searchInList,
    required int? focusedId,
  }) {
    return PicPosBox(
      radius: 17,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (searchInList) SizedBox(width: 240, child: _buildSearch()),
                OutlinedButton.icon(
                  onPressed: _pickCategory,
                  icon: const Icon(PhosphorIconsBold.squaresFour, size: IconScale.action),
                  label: Text(categoryLabel),
                ),
                _buildStats(),
              ],
            ),
          ),
          Divider(height: 1, color: context.picposHairline),
          Expanded(
            child: ProductsTablePicpos(
              scrollController: _scrollController,
              focusedId: focusedId,
              onFocus: (id) => setState(() => _focusedId = id),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedCategoryId =
        ref.watch(productsControllerProvider.select((s) => s.selectedCategoryId));
    final cats = ref.watch(visibleCategoriesProvider).value ?? const [];
    String categoryName = tr('تصنيف');
    for (final c in cats) {
      if (c.id == selectedCategoryId) {
        categoryName = c.name;
        break;
      }
    }
    final categoryLabel =
        selectedCategoryId == null ? tr('كل التصنيفات') : categoryName;
    final items = ref.watch(productsControllerProvider.select((s) => s.items));
    final focused = items.where((p) => p.id == _focusedId).firstOrNull ??
        items.firstOrNull;
    final searchInList = MediaQuery.sizeOf(context).width < _headerSearchFrom;

    return AppShortcuts(
      searchFocusNode: _searchFocusNode,
      searchController: _searchController,
      onNew: _addProduct,
      child: PicPosScreenScaffold(
        title: tr('الأصناف'),
        subtitle: tr('إدارة المنتجات والتسعير'),
        icon: PhosphorIconsBold.package,
        headerSearch: searchInList
            ? null
            : SizedBox(width: 280, child: _buildSearch()),
        headerActions: _buildHeaderActions(),
        body: Column(
          children: [
            Expanded(
              child: PicPosSplitLayout(
                list: _buildList(
                  categoryLabel: categoryLabel,
                  searchInList: searchInList,
                  focusedId: focused?.id,
                ),
                panel: ProductDetailPanel(product: focused),
              ),
            ),
            const ProductsBulkActionBar(),
          ],
        ),
      ),
    );
  }
}
