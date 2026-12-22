import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_toast.dart';
// 063 (D1-005): dual-approval gate for stock write-offs.
import '../../../services/dual_approval_service.dart';
import '../../../services/admin_commands/remote_command_changes.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/entities/product_entity.dart';
import '../../screens/products/widgets/barcode_print_dialog.dart';
// الحالةُ مشتركةٌ عمداً (‏`inventory_notifier` منطقٌ لا تصميم)، والجداولُ
// الثلاثةُ فوركٌ خاصٌّ بـPicPos بقرار المالك 2026-08-22.
import '../../screens/inventory/inventory_notifier.dart';
import '../widgets/stock_balances_table_picpos.dart';
import '../widgets/inventory_movements_tab_picpos.dart';
import '../widgets/inventory_summary_row_picpos.dart';
import '../../../core/permissions/stock_read_access.dart';
import '../../../data/providers/stock_read_scope_provider.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../picpos_shell/picpos_content_card.dart';
import '../../picpos_shell/picpos_kpi_row.dart';
import '../../../domain/models/picpos_product_view.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';

/// شاشة المخزون بهوية PicPos. تُختار بالعلامة في app_main_screen. fork متوسط:
/// تنظيم الصفحات (paging) للتبويب الأول منسوخ حرفياً من `InventoryScreen`
/// (نفس `productRepositoryProvider.getInventoryProductsPage`) — منطق تنظيم
/// واجهة، ليس منطق أعمال. الهيدر يستبدل `AppBar`، والتبويبات بهوية PicPos.
/// راجع lib/presentation/screens/inventory/inventory_screen.dart (الأصل).
class InventoryPicposScreen extends ConsumerStatefulWidget {
  const InventoryPicposScreen({super.key});

  @override
  ConsumerState<InventoryPicposScreen> createState() =>
      _InventoryPicposScreenState();
}

class _InventoryPicposScreenState extends ConsumerState<InventoryPicposScreen>
    with TickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _adjQtyController = TextEditingController();
  final TextEditingController _adjNotesController = TextEditingController();

  // ── Spec 136 ISS-9b — offset-based infinite scroll for the balances tab ────
  // Held in screen state (not a Riverpod family-notifier — the project is on
  // Riverpod 3 without a family-notifier precedent). Each page is fetched +
  // appended once so the whole catalog browses smoothly. Changing any filter
  // changes [_pagedKey] → a fresh page-0 reload.
  List<ProductEntity> _pagedItems = const [];
  bool _pageLoading = false;
  bool _pageHasMore = true;
  String? _pagedKey;

  String _argsKey(InventoryListArgs a) =>
      '${a.search}|${a.categoryId}|${a.lowStockOnly}|${a.warehouseId}';

  Future<List<int>?> _resolveRestrictIds(int? warehouseId) async {
    try {
      // SEC-4: نطاقُ المستودع — `null` = بلا حصر؛ وإلا تُقصر الصفحاتُ على
      // أصنافٍ لها رصيدٌ في المستودعات المسموحة (أو المستودع المختار منها).
      final m = await ref.read(scopedStockMapProvider(warehouseId).future);
      if (m == null) return null;
      return m.keys.toList();
    } catch (_) {
      return const <int>[]; // warehouse map unavailable → show nothing, not all
    }
  }

  Future<void> _loadInventoryPage(InventoryListArgs args,
      {required bool reset}) async {
    if (_pageLoading) return;
    if (!reset && !_pageHasMore) return;
    setState(() => _pageLoading = true);
    try {
      final repo = ref.read(productRepositoryProvider);
      final restrict = await _resolveRestrictIds(args.warehouseId);
      final offset = reset ? 0 : _pagedItems.length;
      final page = await repo.getInventoryProductsPage(
        limit: kInventoryPageSize,
        offset: offset,
        search: args.search.isEmpty ? null : args.search,
        categoryId: args.categoryId,
        lowStockOnly: args.lowStockOnly,
        restrictToIds: restrict,
      );
      if (!mounted) return;
      setState(() {
        _pagedItems = reset ? page : [..._pagedItems, ...page];
        _pageHasMore = page.length == kInventoryPageSize;
        _pageLoading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _pageLoading = false);
      debugPrint('[Inventory] page load failed: $e');
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    _adjQtyController.dispose();
    _adjNotesController.dispose();
    super.dispose();
  }

  /// يُزامن طولَ المتحكّم مع عدد التبويبات المسموحة (SEC-4): الأرصدةُ
  /// بـ`inventory_view` والحركاتُ بـ`stock_view`.
  void _syncTabs(int count) {
    final len = count < 1 ? 1 : count;
    if (_tabController.length == len) return;
    final old = _tabController;
    _tabController = TabController(length: len, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(inventoryNotifierProvider);
    final categoriesAsync = ref.watch(visibleCategoriesProvider);
    final unitMapAsync = ref.watch(baseUnitNamesProvider);

    // SEC-4: الأرصدةُ بـ`inventory_view` والحركاتُ بـ`stock_view` — كلٌّ على حدة.
    final canBalances = ref.watch(canViewStockBalancesProvider);
    final canMovements = ref.watch(canViewStockMovementsProvider);
    final restricted =
        ref.watch(readableStockWarehouseIdsProvider).value != null;
    _syncTabs((canBalances ? 1 : 0) + (canMovements ? 1 : 0));
    final tabs = <(Tab, Widget)>[
      if (canBalances)
        (
          Tab(
            text: tr('أرصدة المستودع'),
            icon: const Icon(PhosphorIconsBold.package),
          ),
          _buildBalancesTab(categoriesAsync, unitMapAsync),
        ),
      if (canMovements)
        (
          Tab(
            text: tr('حركة الأصناف'),
            icon: const Icon(PhosphorIconsBold.arrowsLeftRight),
          ),
          const InventoryMovementsTabPicpos(),
        ),
    ];

    return PicPosScreenScaffold(
      title: tr('المخزون'),
      icon: PhosphorIconsBold.warehouse,
      subHeader: tabs.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 4),
              child: Column(
                children: [
                  if (canBalances) ...[
                    _buildKpiRow(),
                    const SizedBox(height: 12),
                    // إجماليُّ القيمة والتكلفة عالميٌّ (SQL) فلا يُعرض لمحصورٍ بنطاق.
                    if (!restricted) ...[
                      const InventorySummaryRowPicpos(),
                      const SizedBox(height: 12),
                    ],
                  ],
                  Row(children: [
                    Expanded(child: _buildSearchField(context, ref)),
                    const SizedBox(width: 12),
                    _buildWarehouseFilter(context, ref),
                    const SizedBox(width: 12),
                    _buildCategoryFilter(context, ref),
                    if (canBalances) ...[
                      const SizedBox(width: 12),
                      _buildLowStockToggle(ref, state),
                    ],
                  ]),
                  const SizedBox(height: 8),
                  TabBar(
                    controller: _tabController,
                    tabs: [for (final t in tabs) t.$1],
                  ),
                ],
              ),
            ),
      body: tabs.isEmpty
          ? PicPosEmptyState(
              icon: PhosphorIconsBold.lockKey,
              title: tr('لا تملك صلاحية عرض المخزون'),
              hint: tr('اطلب من المسؤول منحك صلاحية «عرض المخزون»'),
            )
          : TabBarView(
              controller: _tabController,
              children: [for (final t in tabs) t.$2],
            ),
    );
  }

  /// صفُّ العدّادات — `invKpis` في التصميم.
  ///
  /// ⚠️ **على الصفحة المحمَّلة لا على المستودع كلِّه.** تبويبُ الأرصدة مُصفَّحٌ
  /// (`_pagedItems` + `loadNextPage`)، فما في الذاكرة شريحةٌ لا الكلّ —
  /// والتسمياتُ تقول «في الصفحة» صراحةً. نفسُ قرارِ شاشة الأصناف.
  ///
  /// وصفُّ [InventorySummaryRowPicpos] أسفلَه شيءٌ آخر: يعرض قيمةَ المخزون
  /// وتكلفتَه من مزوِّدٍ يجمعها في SQL، فهو إجماليٌّ حقيقيٌّ ولا يُخلط بهذه.
  Widget _buildKpiRow() {
    // SEC-4: لمحصورٍ بنطاق مستودعات يُحسب «تحت الحدّ» من رصيد نطاقه لا الإجمالي.
    final scoped = ref
        .watch(
          scopedStockMapProvider(
            ref.watch(inventoryNotifierProvider).selectedWarehouseId,
          ),
        )
        .value;
    final kpis = PicPosProductKpis.from([
      for (final p in _pagedItems)
        (
          salePrice: p.salePrice,
          costPrice: p.costPrice,
          currentStock: scoped == null ? p.currentStock : (scoped[p.id] ?? 0.0),
          minStock: p.minStock,
          trackInventory: p.trackInventory,
          isActive: p.isActive,
        ),
    ]);

    return PicPosKpiRow(
      kpis: [
        PicPosKpi(
          label: tr('أصناف في الصفحة'),
          value: '${kpis.loaded}',
          icon: PhosphorIconsBold.package,
          tint: AppColors.primary,
        ),
        PicPosKpi(
          label: tr('نشط في الصفحة'),
          value: '${kpis.active}',
          icon: PhosphorIconsBold.checkCircle,
          tint: AppColors.success,
        ),
        PicPosKpi(
          label: tr('تحت الحد الأدنى'),
          value: '${kpis.belowMinStock}',
          icon: PhosphorIconsBold.warningCircle,
          tint: kpis.belowMinStock > 0 ? AppColors.warning : AppColors.success,
        ),
        PicPosKpi(
          label: tr('بلا تكلفة مسجّلة'),
          value: '${kpis.missingCost}',
          icon: PhosphorIconsBold.currencyCircleDollar,
          tint: kpis.missingCost > 0 ? AppColors.warning : AppColors.success,
        ),
      ],
    );
  }

  Widget _buildSearchField(BuildContext context, WidgetRef ref) {
    return TextField(
      controller: _searchController,
      onChanged: (v) =>
          ref.read(inventoryNotifierProvider.notifier).setSearchQuery(v),
      decoration: InputDecoration(
        hintText: tr('بحث عن صنف أو كود...'),
        prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.action),
        filled: true,
        fillColor: Theme.of(context).cardColor,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: context.picposHairline),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      ),
    );
  }

  Widget _buildWarehouseFilter(BuildContext context, WidgetRef ref) {
    final warehousesAsync = ref.watch(allWarehousesProvider);
    // SEC-4: لا يُعرض مستودعٌ خارج نطاق المستخدم (فرعاً أو تخصيصاً).
    final readableAsync = ref.watch(readableStockWarehouseIdsProvider);
    if (!readableAsync.hasValue) return const SizedBox.shrink();
    final readable = readableAsync.value;
    return warehousesAsync.when(
      data: (all) {
        final warehouses = [
          for (final w in all)
            if (StockReadAccess.inScope(readable, w.id)) w,
        ];
        if (warehouses.length <= 1) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.picposHairline),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int?>(
              value: ref.watch(inventoryNotifierProvider).selectedWarehouseId,
              hint:  Text(tr('كل المستودعات')),
              items: [
                 DropdownMenuItem(value: null, child: Text(tr('كل المستودعات'))),
                ...warehouses.map(
                  (w) => DropdownMenuItem(value: w.id, child: Text(trData(w.name))),
                ),
              ],
              onChanged: (v) =>
                  ref.read(inventoryNotifierProvider.notifier).setWarehouse(v),
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }

  Widget _buildCategoryFilter(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(visibleCategoriesProvider);
    return categoriesAsync.when(
      data: (cats) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.picposHairline),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<int?>(
            value: ref.watch(inventoryNotifierProvider).selectedCategoryId,
            hint:  Text(tr('كل التصنيفات')),
            items: [
               DropdownMenuItem(value: null, child: Text(tr('كل التصنيفات'))),
              ...cats.map(
                (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
              ),
            ],
            onChanged: (v) =>
                ref.read(inventoryNotifierProvider.notifier).setCategory(v),
          ),
        ),
      ),
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }

  Widget _buildLowStockToggle(WidgetRef ref, InventoryState state) {
    return FilterChip(
      label:  Text(tr('نواقص المخزون')),
      selected: state.showLowStockOnly,
      onSelected: (v) =>
          ref.read(inventoryNotifierProvider.notifier).toggleLowStock(v),
      selectedColor: AppColors.warning.withValues(alpha: 0.2),
      checkmarkColor: AppColors.warning,
      labelStyle: TextStyle(
        color: state.showLowStockOnly ? AppColors.warning : context.picposMuted,
        fontWeight: state.showLowStockOnly
            ? FontWeight.bold
            : FontWeight.normal,
      ),
    );
  }

  Widget _buildBalancesTab(
    AsyncValue<List<Category>> categoriesAsync,
    AsyncValue<Map<int, String>> unitMapAsync,
  ) {
    final state = ref.watch(inventoryNotifierProvider);
    final selectedWarehouseId = state.selectedWarehouseId;

    // Spec 136 ISS-9 + ISS-9b — DB-filtered + OFFSET-paginated product list.
    // Each page is fetched + mapped once and appended on scroll, so the whole
    // catalog browses smoothly without ever materialising it all at once.
    // Changing any filter spins a fresh controller (family key) → resets paging.
    final InventoryListArgs listArgs = (
      search: state.searchQuery,
      categoryId: state.selectedCategoryId,
      lowStockOnly: state.showLowStockOnly,
      warehouseId: selectedWarehouseId,
    );
    // Reset + load page 0 whenever the filter signature changes (or first
    // build). Setting _pagedKey synchronously dedupes re-scheduling across
    // rebuilds; the actual fetch runs post-frame to avoid setState-in-build.
    final epoch = ref.watch(remoteCommandsEpochProvider).value ?? 0;
    final key = '${_argsKey(listArgs)}|$epoch';
    if (key != _pagedKey && !_pageLoading) {
      _pagedKey = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadInventoryPage(listArgs, reset: true);
      });
    }
    final AsyncValue<List<ProductEntity>> productsAsync =
        (_pagedItems.isEmpty && _pageLoading)
            ? const AsyncValue.loading()
            : AsyncValue.data(_pagedItems);

    // Load per-warehouse stock map when a warehouse is selected
    // SEC-4: المصدرُ مقصورٌ على النطاق؛ `null` = بلا حصر ولا مستودع مختار.
    final scopedMap = ref.watch(scopedStockMapProvider(selectedWarehouseId));
    final warehouseStockMap = scopedMap.value ?? <int, double>{};
    final filterByWarehouse = selectedWarehouseId != null ||
        scopedMap.value != null ||
        !scopedMap.hasValue;

    // Spec 032 v3 — ALWAYS render the Card(StockBalancesTable) even when
    // categories / units haven't loaded yet. The previous code returned
    // ShimmerLoading.list() during async transitions, which destroyed
    // the table's Element (and therefore its State + ScrollController);
    // a scroll gesture in flight would silently drop. The user reported
    // "vertical scroll doesn't respond" and the diagnostic trace
    // confirmed `stock_balances_table rebuild #1` reset multiple times
    // mid-session. Now we feed empty maps to the table while async
    // sources are loading; category/unit labels read as blank during
    // the brief warm-up but the table widget identity stays stable.
    final categoryMap = ref.watch(categoryNameMapProvider);
    final unitMap = unitMapAsync.maybeWhen(
      data: (m) => m,
      orElse: () => const <int, String>{},
    );
    // Surface category-load errors in a banner; don't kill the table.
    final categoriesError = categoriesAsync.maybeWhen(
      error: (e, _) => tr('خطأ في تحميل التصنيفات: {e}', {'e': e}),
      orElse: () => null,
    );

    return PicPosContentCard(
      child: Column(
        children: [
          if (categoriesError != null)
            Container(
              width: double.infinity,
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: AppColors.error.withValues(alpha: 0.08),
              child: Text(
                categoriesError,
                style: const TextStyle(color: AppColors.error, fontSize: FontScale.caption),
              ),
            ),
          Expanded(
            child: StockBalancesTablePicpos(
              productsAsync: productsAsync,
              expiryMap: const {},
              categoryMap: categoryMap,
              unitMap: unitMap,
              onAdjustStock: _showAdjustmentDialog,
              onPrint: (p) => BarcodePrintDialog.show(context, p),
              warehouseStockMap: warehouseStockMap,
              filterByWarehouse: filterByWarehouse,
              // Spec 136 ISS-9b — append the next page when the operator
              // scrolls near the end (no-op while loading / once the end is
              // reached).
              onLoadMore: () => _loadInventoryPage(listArgs, reset: false),
              isLoadingMore: _pageLoading && _pagedItems.isNotEmpty,
            ),
          ),
        ],
      ),
    );
  }

  void _showAdjustmentDialog(ProductEntity product) {
    _adjQtyController.clear();
    _adjNotesController.clear();
    String adjustmentType = 'add';
    // R2: re-entrancy guard declared OUTSIDE StatefulBuilder so it survives
    // rebuilds. Without it a rapid double-tap on "حفظ التسوية" mints two
    // distinct adjustmentEventGids (Spec 135 BUG-A) → two stock movements +
    // two JEs for one logical adjustment.
    bool saving = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(tr('تسوية مخزون: {p0}', {'p0': product.name})),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: adjustmentType,
                  items:  [
                    DropdownMenuItem(
                      value: 'add',
                      child: Text(tr('إضافة للمخزون')),
                    ),
                    DropdownMenuItem(
                      value: 'remove',
                      child: Text(tr('سحب من المخزون')),
                    ),
                    DropdownMenuItem(
                      value: 'waste',
                      child: Text(tr('هدر / تالف')),
                    ),
                    DropdownMenuItem(
                      value: 'damage',
                      child: Text(tr('تلف (ضرر)')),
                    ),
                    DropdownMenuItem(
                      value: 'opening',
                      child: Text(tr('تعديل الرصيد الإفتتاحي')),
                    ),
                  ],
                  onChanged: (v) => setDialogState(() => adjustmentType = v!),
                  decoration:  InputDecoration(labelText: tr('نوع التسوية')),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _adjQtyController,
                  keyboardType: TextInputType.number,
                  decoration:  InputDecoration(
                    labelText: tr('الكمية'),
                    suffixText: tr('وحدة'),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _adjNotesController,
                  decoration:  InputDecoration(
                    labelText: tr('ملاحظات (اختياري)'),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child:  Text(tr('إلغاء')),
              ),
              ElevatedButton(
                onPressed: saving
                    ? null
                    : () async {
                  final qty = double.tryParse(_adjQtyController.text) ?? 0;
                  if (qty <= 0) return;

                  setDialogState(() => saving = true);
                  try {
                    // 063 (D1-005): dual-approval gate for write-off-class
                    // adjustments (waste / damage / sizable remove). The
                    // settings flag dual_approval_stockWriteOff_enabled is
                    // OFF by default — no dialog, no UX change.
                    final isWriteOff = adjustmentType == 'waste' ||
                        adjustmentType == 'damage' ||
                        adjustmentType == 'remove';
                    if (isWriteOff) {
                      final approved =
                          await DualApprovalService.requireApprovalForOp(
                        context,
                        ref,
                        operation: DualApprovalOperation.stockWriteOff,
                        details: '${product.name} — $adjustmentType × $qty',
                      );
                      if (!approved) {
                        if (context.mounted) {
                          AppToast.show(
                            context,
                            tr('الموافقة الثنائية مرفوضة — لم يتم تنفيذ التسوية'),
                            type: ToastType.warning,
                          );
                        }
                        return;
                      }
                    }
                    await ref
                        .read(inventoryNotifierProvider.notifier)
                        .adjustStock(
                          productId: product.id,
                          quantity: qty,
                          adjustmentType: adjustmentType,
                          notes: _adjNotesController.text,
                          currentStock: product.currentStock,
                        );
                    // #3: force the balances list (local paged State) to reload
                    // page-0 so the edited row shows its new stock immediately,
                    // instead of only after leaving and re-entering the screen.
                    ref.invalidate(scopedStockMapProvider);
                    if (mounted) setState(() => _pagedKey = null);
                    if (context.mounted) Navigator.pop(context);
                  } finally {
                    // Reset only if the dialog is still on screen (reject /
                    // error path). On the success path we've already popped,
                    // so the StatefulBuilder is gone — skip to avoid
                    // setState-after-dispose.
                    if (context.mounted) {
                      setDialogState(() => saving = false);
                    }
                  }
                },
                child:  Text(tr('حفظ التسوية')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
