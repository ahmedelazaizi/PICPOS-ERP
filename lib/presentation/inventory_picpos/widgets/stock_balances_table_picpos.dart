import 'package:picpos_erp/core/i18n/tr.dart';
// جدولُ أرصدة المخزون بهويّة PicPos — **فوركٌ بقرار المالك 2026-08-22**
// («انسخه إلى PicPos ولا تشارك تعديلاتِ PicPos على UralCash»).
//
// المصدر: `lib/presentation/screens/inventory/widgets/stock_balances_table.dart`
// ويبقى بلا مساسٍ لشاشة UralCash.
//
// ⚠️ **و`inventory_notifier` لم يُفرَك عمداً.** هو حالةٌ ومنطقُ ترشيحٍ لا
// تصميم، ويقرؤه شريطُ الفلاتر المشتركُ وجدولُ الحركات معاً. فنسخُه كان
// سيُنشئ حالةً ثانيةً تنحرف عن الأولى — والقرارُ يمنع مشاركةَ **التعديل** مع
// UralCash، لا يأمر بمضاعفةِ المحرّك.
//
// ما تغيّر: عمقُ الاستيراد، اسمُ الصنف العامّ، وشريطُ امتلاءِ المخزون تحت
// الرصيد (‏`barW`/`barC` في التصميم). ولا منطقَ تغيّر.
import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../picpos_shell/b/picpos_b.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../domain/models/picpos_product_view.dart';
import '../../../core/diagnostics/perf_trace.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/entities/product_entity.dart';
import '../../../core/widgets/shimmer_loading.dart';
import '../../../data/providers/providers.dart';
import '../../screens/inventory/inventory_notifier.dart';
import 'in_transit_stock_indicator.dart';
import 'stock_location_cell_picpos.dart';

// ─── Column widths (Spec 032 v2 — flex distribution) ─────────────────────
//
// Same flex-on-wide / SCV-on-narrow approach as products_table. Three
// flex columns (barcode, name, category); the rest are fixed pixel
// widths. The vertical scrollbar sits flush at the screen's right edge
// in flex mode (no horizontal scroll engages).
/// أعمدةُ B: الصنف (ومعه الكود والباركود والوحدة) · التصنيف · المخزون · الموقع ·
/// الحالة (ومعها الصلاحية) · الإجراءات. الاسمُ يأخذ الباقي، والتصنيفُ ينطوي تحت
/// الاسم حين يضيق الجدول، فتبقى الأفعالُ ظاهرةً بلا تمريرٍ أفقي.
class _Columns {
  _Columns(double viewport)
      : category = viewport >= 760 ? 96 : 0,
        stock = viewport >= 760 ? 170 : 148,
        location = viewport >= 760 ? 112 : 94,
        status = viewport >= 760 ? 104 : 92,
        actions = 148 {
    final fixed = category + stock + location + status + actions;
    name = viewport - fixed < _kMinNameWidth
        ? _kMinNameWidth
        : viewport - fixed;
    total = fixed + name;
  }

  final double category;
  final double stock;
  final double location;
  final double status;
  final double actions;
  late final double name;
  late final double total;
}

const double _kMinNameWidth = 170;
const double _kRowHeight = 56;
const double _kHeaderHeight = 44;
class StockBalancesTablePicpos extends ConsumerStatefulWidget {
  final AsyncValue<List<ProductEntity>> productsAsync;
  final Map<int, String> categoryMap;
  final Map<int, String> unitMap;
  final Map<int, DateTime> expiryMap;
  final void Function(ProductEntity) onAdjustStock;
  final void Function(ProductEntity) onPrint;
  final Map<int, double> warehouseStockMap;
  final bool filterByWarehouse;
  // Spec 136 ISS-9b — infinite scroll: fired when the operator scrolls near
  // the end so the screen can append the next page; [isLoadingMore] shows a
  // footer spinner while a page is in flight.
  final VoidCallback? onLoadMore;
  final bool isLoadingMore;

  const StockBalancesTablePicpos({
    super.key,
    required this.productsAsync,
    required this.categoryMap,
    this.unitMap = const {},
    required this.expiryMap,
    required this.onAdjustStock,
    required this.onPrint,
    this.warehouseStockMap = const {},
    this.filterByWarehouse = false,
    this.onLoadMore,
    this.isLoadingMore = false,
  });

  @override
  ConsumerState<StockBalancesTablePicpos> createState() => _StockBalancesTableState();
}

class _StockBalancesTableState extends ConsumerState<StockBalancesTablePicpos> {
  // Cluster 024 / Issue 3 — multi-barcode index for the inventory search.
  // Loaded once so the synchronous filter can match scanned alternate UPCs
  // (stored on `product_barcodes`) in addition to the primary `barcode`
  // column.
  Map<String, int> _barcodeToProductId = {};

  // Spec 030 — explicit scroll controllers for vertical (ListView.builder)
  // and horizontal (header + body share). Always-on scrollbars give the
  // operator a draggable thumb to jump through long inventories.
  final ScrollController _vScrollController = ScrollController();
  final ScrollController _hScrollController = ScrollController();

  // Spec 032 v3 diagnostic — same rebuild + scroll counters as
  // products_table so we can compare the two screens' behaviour from
  // the log file.
  final _tableBuilds =
      PerfRebuildCounter('stock_balances_table', everyN: 10);
  final _layoutBuilds =
      PerfRebuildCounter('stock_balances_table.layout', everyN: 50);
  final _scrollLog = PerfScrollLogger('stock_balances', throttleMs: 100);
  bool _scrollListenerAttached = false;

  @override
  void initState() {
    super.initState();
    _loadBarcodeIndex();
    // Spec 136 ISS-9b — single scroll listener: triggers infinite-scroll
    // load-more near the end, and (in perf-debug) logs scroll positions.
    _vScrollController.addListener(_onScroll);
    _scrollListenerAttached = true;
  }

  void _onScroll() {
    if (!_vScrollController.hasClients) return;
    final pos = _vScrollController.position;
    if (kPerfDebug) {
      _scrollLog.log(pos.pixels, pos.maxScrollExtent);
    }
    // Within ~600px of the bottom → ask the screen for the next page. The
    // callback is a no-op while a page is loading or once the end is reached.
    if (widget.onLoadMore != null &&
        pos.pixels >= pos.maxScrollExtent - 600) {
      widget.onLoadMore!();
    }
  }

  @override
  void dispose() {
    _vScrollController.dispose();
    _hScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadBarcodeIndex() async {
    try {
      final repo = ref.read(productRepositoryProvider);
      final pairs = await repo.getAllProductBarcodes();
      if (!mounted) return;
      setState(() {
        _barcodeToProductId = {
          for (final pair in pairs) pair.barcode.toLowerCase(): pair.productId,
        };
      });
    } catch (_) {/* fallback to primary-column-only search */}
  }

  double _stockFor(ProductEntity p) {
    if (widget.filterByWarehouse) {
      return widget.warehouseStockMap[p.id] ?? 0.0;
    }
    return p.currentStock;
  }

  List<ProductEntity> _filterProducts(
    List<ProductEntity> products,
    InventoryState state,
  ) {
    var filtered = products.toList();

    if (widget.filterByWarehouse) {
      filtered = filtered
          .where((p) => widget.warehouseStockMap.containsKey(p.id))
          .toList();
    }

    if (state.showLowStockOnly) {
      filtered = filtered.where((p) => _stockFor(p) <= p.minStock).toList();
    }

    final query = state.searchQuery.toLowerCase();
    if (query.isNotEmpty) {
      // Cluster 024 / Issue 3 — also match on primary barcode + multi-barcode
      // entries from product_barcodes so a scanned UPC works in this search.
      final extraIds = <int>{};
      _barcodeToProductId.forEach((bc, pid) {
        if (bc.contains(query)) extraIds.add(pid);
      });
      filtered = filtered
          .where(
            (p) =>
                p.name.toLowerCase().contains(query) ||
                p.code.toLowerCase().contains(query) ||
                (p.barcode?.toLowerCase().contains(query) ?? false) ||
                extraIds.contains(p.id),
          )
          .toList();
    }
    if (state.selectedCategoryId != null) {
      filtered = filtered
          .where((p) => p.categoryId == state.selectedCategoryId)
          .toList();
    }
    return filtered;
  }

  /// Issue 8 (Feature 018): originally a 500-row cap to keep the stock
  /// DataTable from freezing the UI thread on large categories. Spec 030
  /// replaced DataTable2 with ListView.builder, which renders only the
  /// ~20 visible rows regardless of list length.
  ///
  /// Spec 136 ISS-9b: the list is now OFFSET-paginated (load-on-scroll), so the
  /// in-memory set is bounded by how far the operator has scrolled — a 5000 cap
  /// would wrongly stop infinite scroll on big catalogs. Raised to a high
  /// absolute safety ceiling that real catalogs never hit.
  static const int _maxRenderedRows = 200000;

  @override
  Widget build(BuildContext context) {
    _tableBuilds.tick();
    final state = ref.watch(inventoryNotifierProvider);

    return widget.productsAsync.when(
      data: (products) {
        final filteredAll = _filterProducts(products, state);
        final wasTruncated = filteredAll.length > _maxRenderedRows;
        final filteredProducts = wasTruncated
            ? filteredAll.take(_maxRenderedRows).toList()
            : filteredAll;

        if (filteredProducts.isEmpty) {
          return  Center(
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    PhosphorIconsBold.archive,
                    size: IconScale.illustration,
                    color: context.picposMuted,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    tr('لا توجد أصناف مطابقة للبحث'),
                    style: TextStyle(color: context.picposSecondary),
                  ),
                ],
              ),
            ),
          );
        }

        return Column(
          children: [
            if (wasTruncated)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                color: AppColors.warning.withValues(alpha: 0.08),
                child: Text(
                  tr('يتم عرض أول {_maxRenderedRows} من {p0} صنف. استخدم البحث لتضييق النتائج.', {'_maxRenderedRows': _maxRenderedRows, 'p0': filteredAll.length}),
                  style: const TextStyle(
                    color: AppColors.warning,
                    fontSize: FontScale.caption,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Expanded(child: _buildTable(context, filteredProducts)),
          ],
        );
      },
      loading: () => ShimmerLoading.list(),
      error: (e, _) => Center(child: Text(tr('خطأ في تحميل المخزون: {e}', {'e': e}))),
    );
  }

  Widget _buildTable(
      BuildContext context, List<ProductEntity> filteredProducts) {
    // Spec 032 — adaptive name column + decoupled scrollbars. When the
    // viewport fits everything, no horizontal scroll is needed and the
    // vertical scrollbar sits flush at the screen's right edge. When it
    // doesn't fit, both scrollbars hover at the visible edges (vertical
    // at right, horizontal at bottom) regardless of horizontal scroll
    // position — the operator can grab either one without first scrolling
    // the other.
    return LayoutBuilder(
      builder: (context, constraints) {
        _layoutBuilds.tick();
        final viewportWidth = constraints.maxWidth;
        final columns = _Columns(viewportWidth);

        // Spec 136 ISS-9b — a fixed-height footer spinner row while the next
        // page loads (kept at _kRowHeight so the itemExtent stays uniform).
        final showFooter = widget.isLoadingMore;
        Widget buildRows() => ListView.builder(
              controller: _vScrollController,
              itemCount: filteredProducts.length + (showFooter ? 1 : 0),
              itemExtent: _kRowHeight,
              itemBuilder: (ctx, i) {
                if (i >= filteredProducts.length) {
                  return const SizedBox(
                    height: _kRowHeight,
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                final p = filteredProducts[i];
                return _StockBalanceRow(
                  key: ValueKey(p.id),
                  product: p,
                  stock: _stockFor(p),
                  categoryLabel:
                      widget.categoryMap[p.categoryId] ?? tr('غير مصنف'),
                  unitLabel: widget.unitMap[p.id] ?? tr('قطعة'),
                  expiryDate: widget.expiryMap[p.id],
                  isStriped: i.isOdd,
                  columns: columns,
                  onAdjust: () => widget.onAdjustStock(p),
                  onPrint: () => widget.onPrint(p),
                );
              },
            );

        if (columns.total <= viewportWidth) {
          return Scrollbar(
            controller: _vScrollController,
            thumbVisibility: true,
            child: Column(
              children: [
                _StockBalancesHeader(columns),
                Expanded(child: buildRows()),
              ],
            ),
          );
        }

        // Narrow-screen fallback: keep horizontal scroll.
        return Scrollbar(
          controller: _hScrollController,
          thumbVisibility: true,
          notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
          child: SingleChildScrollView(
            controller: _hScrollController,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: columns.total,
              child: Column(
                children: [
                  _StockBalancesHeader(columns),
                  Expanded(
                    child: Scrollbar(
                      controller: _vScrollController,
                      thumbVisibility: true,
                      child: buildRows(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
class _StockBalancesHeader extends StatelessWidget {
  const _StockBalancesHeader(this.columns);

  final _Columns columns;

  @override
  Widget build(BuildContext context) {
    final head = TextStyle(
      fontSize: FontScale.compat115,
      fontWeight: FontWeight.w800,
      color: context.picposMuted,
    );
    Widget cell(String text, double width, {String? sub}) => SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text,
                    style: head, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (sub != null)
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: head.copyWith(
                        fontSize: FontScale.compat105,
                        fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          ),
        );
    return Container(
      height: _kHeaderHeight,
      decoration: BoxDecoration(
        color: context.picposField,
        border: Border(
          bottom: BorderSide(color: context.picposHairline, width: 1),
        ),
      ),
      child: Row(
        children: [
          cell(tr('الصنف'), columns.name,
              sub: '${tr('كود')} · ${tr('الباركود')} · ${tr('الوحدة')}'),
          if (columns.category > 0) cell(tr('التصنيف'), columns.category),
          cell(tr('المخزون'), columns.stock),
          cell(tr('الموقع'), columns.location),
          cell(tr('الحالة'), columns.status, sub: tr('الصلاحية')),
          cell(tr('إجراءات'), columns.actions),
        ],
      ),
    );
  }
}
class _StockBalanceRow extends StatelessWidget {
  const _StockBalanceRow({
    super.key,
    required this.product,
    required this.stock,
    required this.categoryLabel,
    required this.unitLabel,
    required this.expiryDate,
    required this.isStriped,
    required this.columns,
    required this.onAdjust,
    required this.onPrint,
  });

  final ProductEntity product;
  final double stock;
  final String categoryLabel;
  final String unitLabel;
  final DateTime? expiryDate;
  final bool isStriped;
  final _Columns columns;
  final VoidCallback onAdjust;
  final VoidCallback onPrint;

  @override
  Widget build(BuildContext context) {
    final isOut = stock <= 0;
    final isLow = stock <= product.minStock && !isOut;
    final stockColor = isOut
        ? context.picposInk(PicPosTone.bad)
        : isLow
            ? context.picposInk(PicPosTone.warn)
            : context.picposText;
    final meta = [
      product.code,
      product.barcode ?? '-',
      unitLabel,
      if (columns.category == 0) categoryLabel,
    ].join(' · ');

    return Container(
      height: _kRowHeight,
      decoration: BoxDecoration(
        color: isStriped
            ? Theme.of(context).colorScheme.surface.withValues(alpha: 0.4)
            : Colors.transparent,
        border: Border(
          bottom: BorderSide(color: context.picposHairline, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          _cell(
            columns.name,
            Tooltip(
              message: '${product.name}\n$meta',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: FontScale.bodySmall,
                        fontWeight: FontWeight.w700),
                  ),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: FontScale.micro, color: context.picposMuted),
                  ),
                ],
              ),
            ),
          ),
          if (columns.category > 0)
            _cell(
              columns.category,
              Text(
                categoryLabel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: FontScale.caption),
              ),
            ),
          _cell(
            columns.stock,
            StockCellWithInTransit(
              productId: product.id,
              child: StockCellPicpos(
                stock: stock,
                minStock: product.minStock,
                trackInventory: product.trackInventory,
                stockColor: stockColor,
              ),
            ),
          ),
          _cell(columns.location, StockLocationCellPicpos(productId: product.id)),
          _cell(
            columns.status,
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _StockStatusBadge(isOut: isOut, isLow: isLow),
                  if (product.trackExpiry)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: _ExpiryBadge(expiryDate: expiryDate),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: columns.actions,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(PhosphorIconsRegular.plusMinus, size: IconScale.action),
                  tooltip: tr('تسوية الجرد'),
                  color: context.picposBrandInk,
                  padding: const EdgeInsets.all(6),
                  constraints:
                      const BoxConstraints(minWidth: 36, minHeight: 36),
                  onPressed: onAdjust,
                ),
                IconButton(
                  icon: const Icon(PhosphorIconsRegular.barcode, size: IconScale.action),
                  tooltip: tr('طباعة باركود'),
                  color: context.picposSecondary,
                  padding: const EdgeInsets.all(6),
                  constraints:
                      const BoxConstraints(minWidth: 36, minHeight: 36),
                  onPressed: onPrint,
                ),
                StockLocationActionPicpos(
                    productId: product.id, productName: product.name),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cell(double width, Widget child) => SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: child,
          ),
        ),
      );
}
/// خليّةُ المخزون على التصميم: الرصيدُ وبجانبه «حد أدنى …»، وتحتهما شريطُ
/// امتلاء.
///
/// ⚠️ **والشريطُ يختفي حين لا مرجعَ لقياسه** — لا يُرسم فارغاً ولا ممتلئاً.
/// راجع [picposStockFillRatio]: حدٌّ أدنى صفريٌّ يعني «غيرُ مضبوط» (وهو
/// افتراضُ العمود في القاعدة)، فرسمُ شريطٍ حينها ادّعاءُ قياسٍ لا مرجعَ له.
///
/// والمرجعُ **الحدُّ الأدنى لا سعةُ المخزن**: لا سعةَ قصوى في النظام، فامتلاءٌ
/// كاملٌ يعني بلوغَ الحدِّ الأدنى فأكثر — لا أنّ الرفَّ ملآن.
/// ⚠️ **عامّةٌ و`@visibleForTesting` عمداً** — نفسُ نمطِ
/// `buildProductSalePriceCell` في جدول الأصناف، ولنفسِ السبب المكتوبِ هناك:
/// تركيبُ [StockBalancesTablePicpos] كاملةً يجرّ `AppDatabase` حقيقيّةً
/// (‏درسُ دفعة ٦أ). ولو تُركت خاصّةً لاضطرّ الاختبارُ إلى بناء **نسخةٍ
/// موازيةٍ** بنفس المنطق — فيُثبت النسخةَ لا التوصيلة، وهو بالضبط ما يحذّر
/// منه رأسُ `task_8_products_grid_permission_gates_test`.
@visibleForTesting
class StockCellPicpos extends StatelessWidget {
  const StockCellPicpos({
    super.key,
    required this.stock,
    required this.minStock,
    required this.trackInventory,
    required this.stockColor,
  });

  final double stock;
  final double minStock;
  final bool trackInventory;
  final Color stockColor;

  @override
  Widget build(BuildContext context) {
    final ratio = picposStockFillRatio(
      currentStock: stock,
      minStock: minStock,
      trackInventory: trackInventory,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                stock.toStringAsFixed(1),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: FontScale.body,
                  fontWeight: FontWeight.w800,
                  color: stockColor,
                ),
              ),
            ),
            if (minStock > 0) ...[
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  tr('حد أدنى {p0}', {'p0': minStock.toStringAsFixed(0)}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.micro,
                    fontWeight: FontWeight.w700,
                    color: context.picposMuted,
                  ),
                ),
              ),
            ],
          ],
        ),
        if (ratio != null) ...[
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 5,
              backgroundColor: context.picposHairline,
              valueColor: AlwaysStoppedAnimation<Color>(stockColor),
            ),
          ),
        ],
      ],
    );
  }
}

class _StockStatusBadge extends StatelessWidget {
  const _StockStatusBadge({required this.isOut, required this.isLow});

  final bool isOut;
  final bool isLow;

  @override
  Widget build(BuildContext context) => isOut
      ? PicPosPill(tr('نفذ'), tone: PicPosTone.bad)
      : isLow
          ? PicPosPill(tr('منخفض'), tone: PicPosTone.warn)
          : PicPosPill(tr('متوفر'), tone: PicPosTone.ok);
}
class _ExpiryBadge extends StatelessWidget {
  const _ExpiryBadge({required this.expiryDate});

  final DateTime? expiryDate;

  @override
  Widget build(BuildContext context) {
    if (expiryDate == null) {
      return PicPosPill(tr('سليم'), tone: PicPosTone.ok);
    }
    final daysUntilExpiry = expiryDate!.difference(DateTime.now()).inDays;
    if (daysUntilExpiry < 0) {
      return PicPosPill(tr('منتهي'), tone: PicPosTone.bad);
    }
    if (daysUntilExpiry <= 30) {
      return PicPosPill(
          tr('قرب الإنتهاء ({daysUntilExpiry} يوم)',
              {'daysUntilExpiry': daysUntilExpiry}),
          tone: PicPosTone.warn);
    }
    return PicPosPill(tr('سليم'), tone: PicPosTone.ok);
  }
}
