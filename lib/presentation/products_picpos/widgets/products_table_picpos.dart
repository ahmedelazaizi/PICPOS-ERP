import 'package:picpos_erp/core/i18n/tr.dart';
// جدولُ الأصناف بهويّة PicPos — فوركٌ مقصودٌ بقرار المالك 2026-08-22 (لا تُشارَك
// تعديلاتُ PicPos على UralCash). المصدر `screens/products/widgets/products_table.dart`
// يبقى كما هو؛ هنا تغيّر الاستيرادُ والأسماءُ العامّة وطبقةُ العرض فقط والمنطقُ حرفيّ.
// الحواراتُ (`ProductEditDialog`/`ProductDeleteDialog`/`BarcodePrintDialog`) تُستورَد.
import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/diagnostics/perf_trace.dart';
import '../../../core/logging/diagnostic_logger.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/shimmer_loading.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/inventory_providers.dart';
import '../../products/providers/products_controller.dart';
import '../../../data/providers/providers.dart';
import '../../screens/products/widgets/product_edit_dialog.dart';
import '../../screens/products/widgets/product_delete_dialog.dart';
import '../../screens/products/widgets/barcode_print_dialog.dart';
import '../../../core/constants/app_constants.dart';
import '../../../domain/entities/product_entity.dart';
import '../../../data/providers/manufacturing_providers.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../widgets/permission_guard.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../shared_widgets/b_panel_actions.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../../domain/models/picpos_product_view.dart';
import '../../picpos_shell/picpos_kpi_row.dart' show picposMuted;

part 'product_detail_panel.dart';

// ─── أعمدةُ الجدول (التصميم B · `05-items-B.html`) ──────────────────────────
//
// القائمةُ تحمل ما يُقارَن؛ وما عداه (التكلفة، متوسط التكلفة، التصنيف، النوع،
// الوحدة، المخزن) وأفعالُ الصنف في لوحة المختار `product_detail_panel.dart`.
const double _kCheckboxColWidth = 44;
const double _kSalePriceColWidth = 112;
const double _kMarginColWidth = 74;
const double _kStockColWidth = 60;
const double _kStatusColWidth = 104;

/// دونه يُطوى «الهامش» (يبقى في اللوحة) كي لا يُهرَس الاسم.
const double _kMarginBelow = 560;

const double _kRowHeight = 48;
const double _kHeaderHeight = 38;
// ─── خلايا محروسة بصلاحيات العرض (دفعة ٨) ────────────────────────────────
//
// `products_price_view` و`products_cost_view` و`products_stock_view` كانت
// أكواد بلا إنفاذ: أعمدة سعر البيع والتكلفة ومتوسط التكلفة والرصيد بتترسم
// لأي حد يقدر يفتح شاشة الأصناف.
//
// الحجب **بتمويه القيمة مش بإخفاء الخلية**: أعمدة الشبكة عرضها ثابت
// (`_kSalePriceColWidth` وإخواتها) والهيدر ودجت منفصل تماماً
// (`_ProductsTableHeader`)، فإخفاء الخلية بيزحلق باقي الصف بعيد عن عناوينه.
//
// الدوال top-level و`@visibleForTesting` عشان الاختبار يبنيها لوحدها —
// تركيب `ProductsTablePicpos` كاملة بيجرّ `AppDatabase` حقيقية (درس دفعة ٦أ).

/// خلية سعر البيع — محروسة بـ`products_price_view`.
@visibleForTesting
Widget buildProductSalePriceCell({
  required double salePrice,
  required double width,
}) {
  return PermissionGuard(
    permission: PermissionCodes.productsPriceView,
    fallback: _maskedCell(width),
    child: _gridTextCell(
      '${salePrice.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}',
      width,
      alignEnd: true,
    ),
  );
}

/// خلية سعر التكلفة — محروسة بـ`products_cost_view`.
@visibleForTesting
Widget buildProductCostPriceCell({
  required double costPrice,
  required double width,
}) {
  return PermissionGuard(
    permission: PermissionCodes.productsCostView,
    fallback: _maskedCell(width),
    child: _gridTextCell(
      '${costPrice.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}',
      width,
      alignEnd: true,
    ),
  );
}

/// خلية متوسط التكلفة — محروسة بـ`products_cost_view` برضه.
///
/// الفرز كان واقف عند عمود «سعر التكلفة» بس، لكن العمود ده بيعرض نفس نوع
/// البيانات (تكلفة مرجّحة) وكمان بيعرض في الـtooltip نسبة الفرق عن سعر
/// التكلفة الحالي — يعني بيسرّب التكلفة حتى لو عمود التكلفة اتحجب.
@visibleForTesting
Widget buildProductAvgCostCell({
  required bool loading,
  required double? value,
  required ProductEntity product,
  required double width,
}) {
  return PermissionGuard(
    permission: PermissionCodes.productsCostView,
    fallback: _maskedCell(width, alignEnd: true),
    child: SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: _AvgCostCell(
            loading: loading,
            value: value,
            product: product,
          ),
        ),
      ),
    ),
  );
}

/// خلية الرصيد — محروسة بـ`products_stock_view`.
@visibleForTesting
Widget buildProductStockCell({
  required double currentStock,
  required double minStock,
  required double width,
}) {
  return PermissionGuard(
    permission: PermissionCodes.productsStockView,
    fallback: _maskedCell(width, alignEnd: true),
    child: SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Builder(
            builder: (context) => Text(
              currentStock.toStringAsFixed(0),
              style: TextStyle(
                color: currentStock <= minStock
                    ? AppColors.error
                    : context.picposText,
                fontWeight: currentStock <= minStock
                    ? FontWeight.bold
                    : FontWeight.normal,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// بديل الخلية المحجوبة — نفس العرض بالظبط عشان الأعمدة تفضل تحت عناوينها.
Widget _maskedCell(double width, {bool alignEnd = false}) => Builder(
      builder: (context) => _gridTextCell(
        '••••',
        width,
        alignEnd: alignEnd,
        color: context.picposMuted,
      ),
    );

Widget _gridTextCell(
  String text,
  double width, {
  double fontSize = 13,
  bool alignEnd = false,
  String? tooltip,
  Color? color,
}) {
  final child = Text(
    text,
    style: TextStyle(fontSize: fontSize, color: color),
    overflow: TextOverflow.ellipsis,
    maxLines: 1,
  );
  return SizedBox(
    width: width,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Align(
        alignment: alignEnd ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: tooltip == null ? child : Tooltip(message: tooltip, child: child),
      ),
    ),
  );
}

/// خلية الهامش — محروسة بـ`products_cost_view`: منه تُستنتج التكلفة.
@visibleForTesting
Widget buildProductMarginCell({
  required double salePrice,
  required double costPrice,
  required double width,
}) {
  return PermissionGuard(
    permission: PermissionCodes.productsCostView,
    fallback: _maskedCell(width, alignEnd: true),
    child: SizedBox(
      width: width,
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: _MarginBadge(salePrice: salePrice, costPrice: costPrice),
      ),
    ),
  );
}

/// جدولُ الأصناف. نقرُ الصفّ يعرضه في اللوحة، ومربّعُ الاختيار للإجراءات
/// الجماعية.
class ProductsTablePicpos extends ConsumerStatefulWidget {
  const ProductsTablePicpos({
    super.key,
    required this.scrollController,
    this.focusedId,
    this.onFocus,
  });

  final ScrollController scrollController;

  /// الصنفُ المعروض في اللوحة.
  final int? focusedId;
  final ValueChanged<int>? onFocus;

  @override
  ConsumerState<ProductsTablePicpos> createState() => _ProductsTableState();
}

class _ProductsTableState extends ConsumerState<ProductsTablePicpos> {
  // Spec 032 v3 diagnostic — rebuild counters help identify whether a
  // perceived scroll lag is caused by excessive whole-table rebuilds or
  // by per-row work. Emit every 10 rebuilds (plus the first 3) to
  // avoid flooding the console.
  final _tableBuilds = PerfRebuildCounter('products_table', everyN: 10);

  @override
  Widget build(BuildContext context) {
    _tableBuilds.tick();
    final buildSw = kPerfDebug ? (Stopwatch()..start()) : null;
    // Spec 030 — narrow watches: each `.select` returns a primitive so the
    // table only rebuilds when the *visible* items list, loading flag, or
    // error string actually change. `selectedIds` is intentionally NOT
    // watched here — selection toggles are observed by individual rows
    // (`_ProductRow`) and by the header's `_HeaderCheckbox` so a single
    // toggle never rebuilds the whole table.
    final products = ref.watch(productsControllerProvider.select((s) => s.items));
    final isLoading = ref.watch(productsControllerProvider.select((s) => s.isLoading));
    final error = ref.watch(productsControllerProvider.select((s) => s.error));
    final lockedCategoryIds = ref.watch(lockedCategoryIdsProvider);

    if (isLoading && products.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: ShimmerLoading.list(itemCount: 6),
      );
    }

    if (error != null && products.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(PhosphorIconsBold.warning, size: IconScale.illustration, color: AppColors.error),
              const SizedBox(height: 12),
              Text(
                error,
                style: const TextStyle(color: AppColors.error, fontSize: FontScale.body),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => ref
                    .read(productsControllerProvider.notifier)
                    .loadNextPage(isRefresh: true),
                icon: const Icon(PhosphorIconsBold.arrowClockwise, size: IconScale.small),
                label:  Text(tr('إعادة المحاولة')),
              ),
            ],
          ),
        ),
      );
    }

    if (!isLoading && products.isEmpty) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.package,
        title: tr('لا توجد أصناف بعد'),
        hint: tr('اضغط "إضافة صنف" لإنشاء أول صنف'),
      );
    }

    if (buildSw != null) {
      buildSw.stop();
      final us = buildSw.elapsedMicroseconds;
      if (us > 5000) {
        // Anything over 5 ms warrants a log line — at 60 fps we have
        // a 16.6 ms budget for the WHOLE frame's build phase.
        unawaited(DiagnosticLogger.log(
          'PERF',
          'products_table sync-build: ${(us / 1000).toStringAsFixed(1)}ms',
        ));
      }
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final showMargin = constraints.maxWidth >= _kMarginBelow;
        return Stack(
          children: [
            Column(
              children: [
                _ProductsTableHeader(showMargin: showMargin),
                Expanded(
                  child: Scrollbar(
                    controller: widget.scrollController,
                    thumbVisibility: true,
                    child: ListView.builder(
                      controller: widget.scrollController,
                      itemCount: products.length,
                      itemExtent: _kRowHeight,
                      itemBuilder: (ctx, i) {
                        final p = products[i];
                        return _ProductRow(
                          key: ValueKey(p.id),
                          product: p,
                          lockedCategoryIds: lockedCategoryIds,
                          showMargin: showMargin,
                          focused: p.id == widget.focusedId,
                          onTap: () => widget.onFocus?.call(p.id),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
            if (isLoading)
              const PositionedDirectional(
                bottom: 8,
                start: 8,
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Sticky header row. `_HeaderCheckbox` is a separate ConsumerWidget so that
/// the master checkbox's tristate updates without rebuilding the rest of
/// the header (and without the parent watching `selectedIds`).
class _ProductsTableHeader extends StatelessWidget {
  const _ProductsTableHeader({required this.showMargin});

  final bool showMargin;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: FontScale.caption,
      fontWeight: FontWeight.w800,
      color: context.picposMuted,
    );
    Widget cell(String text, double width, {bool alignEnd = false}) => SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Align(
          alignment: alignEnd ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
    return Container(
      height: _kHeaderHeight,
      decoration: BoxDecoration(
        color: context.picposField,
        border: Border(bottom: BorderSide(color: context.picposHairline)),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: _kCheckboxColWidth,
            child: Center(child: _HeaderCheckbox()),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text.rich(
                TextSpan(
                  text: tr('اسم الصنف'),
                  children: [
                    TextSpan(
                      text: '  ${tr('الكود')} · ${tr('الباركود')}',
                      style: const TextStyle(fontSize: FontScale.micro, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                style: style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          cell(tr('سعر البيع'), _kSalePriceColWidth, alignEnd: true),
          if (showMargin) cell(tr('الهامش'), _kMarginColWidth, alignEnd: true),
          cell(tr('الرصيد'), _kStockColWidth, alignEnd: true),
          cell(tr('الحالة'), _kStatusColWidth),
        ],
      ),
    );
  }
}

/// Master tristate checkbox. Watches a *summary* of the selection state via
/// `.select` returning a record so the only rebuild trigger is when the
/// summary value itself changes — not on every selection toggle that leaves
/// the summary intact.
class _HeaderCheckbox extends ConsumerWidget {
  const _HeaderCheckbox();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(productsControllerProvider.select((s) {
      if (s.items.isEmpty) return (allSelected: false, anySelected: false);
      final allSel = s.items.every((p) => s.selectedIds.contains(p.id));
      return (allSelected: allSel, anySelected: s.selectedIds.isNotEmpty);
    }));
    return Checkbox(
      value: summary.allSelected,
      tristate: summary.anySelected && !summary.allSelected,
      onChanged: (val) {
        if (val == true) {
          ref.read(productsControllerProvider.notifier).selectAll();
        } else {
          ref.read(productsControllerProvider.notifier).clearSelection();
        }
      },
    );
  }
}

/// One product row. ConsumerWidget so it can `.select` only the slice of
/// state that affects *this* row — the selection state for product.id.
class _ProductRow extends ConsumerWidget {
  const _ProductRow({
    super.key,
    required this.product,
    required this.lockedCategoryIds,
    required this.showMargin,
    required this.focused,
    required this.onTap,
  });

  final ProductEntity product;
  final Set<int> lockedCategoryIds;
  final bool showMargin;
  final bool focused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSelected = ref.watch(productsControllerProvider
        .select((s) => s.selectedIds.contains(product.id)));

    return Material(
      color: focused || isSelected ? context.picposSel : Colors.transparent,
      child: InkWell(
        key: Key('product-row-${product.id}'),
        onTap: onTap,
        child: Container(
          height: _kRowHeight,
          foregroundDecoration: focused
              ? const BoxDecoration(
                  border: BorderDirectional(
                    start: BorderSide(color: AppColors.primary, width: 3),
                  ),
                )
              : null,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: context.picposHairline, width: 0.5),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: _kCheckboxColWidth,
                child: Center(
                  child: Checkbox(
                    value: isSelected,
                    onChanged: (_) => ref
                        .read(productsControllerProvider.notifier)
                        .toggleSelection(product.id),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FontScale.bodySmall,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                          color: context.picposText,
                        ),
                      ),
                      Text(
                        '${product.code} · ${product.barcode ?? '-'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FontScale.micro,
                          height: 1.3,
                          color: context.picposMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              buildProductSalePriceCell(
                salePrice: product.salePrice,
                width: _kSalePriceColWidth,
              ),
              if (showMargin)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: buildProductMarginCell(
                    salePrice: product.salePrice,
                    costPrice: product.costPrice,
                    width: _kMarginColWidth - 8,
                  ),
                ),
              buildProductStockCell(
                currentStock: product.currentStock,
                minStock: product.minStock,
                width: _kStockColWidth,
              ),
              SizedBox(
                width: _kStatusColWidth,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _StatusBadge(
                      product: product,
                      lockedCategoryIds: lockedCategoryIds,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// شارةُ الهامش — `marginFg`/`marginBg` في التصميم.
///
/// الحسابُ كلُّه في [picposMarginBand]/[picposMarginLabel]؛ هذه الودجتُ تختار
/// لوناً وترسم. والمجهولُ (‏تكلفةٌ غيرُ مسجَّلةٍ أو سعرٌ صفر) يُرسم شرطةً
/// رماديّةً — لا «٠٪» ولا «١٠٠٪» يوهمان بربحٍ محسوب.
class _MarginBadge extends StatelessWidget {
  const _MarginBadge({required this.salePrice, required this.costPrice});

  final double salePrice;
  final double costPrice;

  @override
  Widget build(BuildContext context) {
    final band = picposMarginBand(salePrice: salePrice, costPrice: costPrice);
    final label = picposMarginLabel(salePrice: salePrice, costPrice: costPrice);
    final color = switch (band) {
      PicPosMarginBand.unknown => picposMuted(context),
      PicPosMarginBand.negative => AppColors.error,
      PicPosMarginBand.low => AppColors.warning,
      PicPosMarginBand.healthy => AppColors.success,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 31 / 255),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: FontScale.micro,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.product, required this.lockedCategoryIds});

  final ProductEntity product;
  final Set<int> lockedCategoryIds;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final isCategoryLocked =
        p.categoryId != null && lockedCategoryIds.contains(p.categoryId);
    final isExplicitlyUnlocked = p.isLocked; // true means explicitly UNLOCKED
    final effectivelyActive =
        p.isActive && (!isCategoryLocked || isExplicitlyUnlocked);

    String statusText;
    String tooltipText;
    if (!p.isActive) {
      statusText = tr('غير نشط');
      tooltipText = tr('الصنف غير نشط');
    } else if (isCategoryLocked && !isExplicitlyUnlocked) {
      statusText = tr('تصنيف مقفل');
      tooltipText = tr('التصنيف مقفل - اضغط على زر الفتح لفتح هذا الصنف فقط');
    } else if (isCategoryLocked && isExplicitlyUnlocked) {
      statusText = tr('مستثنى ✓');
      tooltipText = tr('الصنف مفتوح رغم قفل التصنيف');
    } else {
      statusText = tr('نشط');
      tooltipText = tr('الصنف نشط');
    }

    return Tooltip(
      message: tooltipText,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: effectivelyActive
              ? (isCategoryLocked
                  ? AppColors.warning.withValues(alpha: 0.1)
                  : AppColors.success.withValues(alpha: 0.1))
              : AppColors.error.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isCategoryLocked && !isExplicitlyUnlocked)
              const Padding(
                padding: EdgeInsetsDirectional.only(end: 4),
                child: Icon(
                  PhosphorIconsBold.lock,
                  size: 10,
                  color: AppColors.error,
                ),
              ),
            Flexible(
              child: Text(
              statusText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: effectivelyActive
                    ? (isCategoryLocked ? AppColors.warning : AppColors.success)
                    : AppColors.error,
                fontSize: FontScale.caption,
              ),
            ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AvgCostCell extends StatelessWidget {
  const _AvgCostCell({
    required this.loading,
    required this.value,
    required this.product,
  });

  final bool loading;
  final double? value;
  final ProductEntity product;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 1),
      );
    }
    if (value == null) {
      return Text('-', style: TextStyle(color: context.picposMuted));
    }
    final diff = product.costPrice > 0
        ? ((value! - product.costPrice) / product.costPrice * 100)
        : 0.0;
    return Tooltip(
      message: tr('الفرق عن سعر التكلفة الحالي: {p0}%', {'p0': diff.toStringAsFixed(1)}),
      child: Text(
        '${value!.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}',
        style: TextStyle(
          fontSize: FontScale.caption,
          color: diff.abs() > 10 ? AppColors.warning : context.picposText,
          fontWeight: diff.abs() > 10 ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }
}
