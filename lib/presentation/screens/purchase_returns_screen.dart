import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../core/constants/app_constants.dart';
import '../../core/design_system/type_scale.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/app_error_handler.dart';
import '../../core/widgets/app_state_view.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/permissions/permission_codes.dart';
import '../../data/providers/providers.dart';
import '../../domain/repositories/purchases_repository.dart' show PurchaseReturnItem;
import '../../services/invoice_generator.dart';
import '../providers/purchase_return_provider.dart';
import '../shared_widgets/purchase_return_save.dart';
import '../widgets/permission_guard.dart'; // B5: Manager approval
import '../widgets/common/common.dart';

// ── Part files (mixin-based extraction) ─────────────────────────────────
part 'purchase_returns/return_logic.dart';
part 'purchase_returns/return_details_panel.dart';
part 'purchase_returns/return_logic_sections.dart';

/// Purchase Returns Screen — Separate sidebar entry under 'المشتريات'
/// Allows viewing purchase invoices, selecting items for return, and processing partial/full returns.
class PurchaseReturnsScreen extends ConsumerStatefulWidget {
  const PurchaseReturnsScreen({super.key});

  @override
  ConsumerState<PurchaseReturnsScreen> createState() => _PurchaseReturnsScreenState();
}

class _PurchaseReturnsScreenState extends ConsumerState<PurchaseReturnsScreen>
    with _PurchaseReturnLogicMixin, _PurchaseReturnDetailsPanelMixin {
  final _searchController = TextEditingController();
  final _returnReasonController = TextEditingController(); // B4
  String _selectedReasonCategory = ''; // B4: Return reason categorization

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(purchaseReturnProvider.notifier).loadInvoices());
  }

  @override
  void dispose() {
    _searchController.dispose();
    _returnReasonController.dispose();
    super.dispose();
  }

  Future<void> _selectFromDate() async {
    final state = ref.read(purchaseReturnProvider);
    final date = await showDatePicker(
      context: context,
      initialDate: state.fromDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (date != null) {
      ref.read(purchaseReturnProvider.notifier).setFromDate(date);
    }
  }

  Future<void> _selectToDate() async {
    final state = ref.read(purchaseReturnProvider);
    final date = await showDatePicker(
      context: context,
      initialDate: state.toDate,
      firstDate: state.fromDate,
      lastDate: DateTime.now(),
    );
    if (date != null) {
      ref.read(purchaseReturnProvider.notifier).setToDate(date);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(purchaseReturnProvider);
    final notifier = ref.read(purchaseReturnProvider.notifier);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Row(
          children: [
            // ── Left Panel: Purchase Invoice List ──
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                     SyncPendingBanner(
                      tableName: 'purchase_returns',
                      label: tr('مرتجع مشتريات'),
                    ),
                    // Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                         Row(
                          children: [
                            const Icon(PhosphorIconsBold.arrowUUpLeft, size: 22, color: AppColors.primary),
                            const SizedBox(width: 8),
                            Text(
                              tr('مرتجع المشتريات'),
                              style: const TextStyle(fontSize: FontScale.section, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        // History Button
                        IconButton.filledTonal(
                          onPressed: showReturnsHistoryDialog,
                          icon: const Icon(PhosphorIconsBold.clockCounterClockwise),
                          tooltip: tr('سجل المرتجعات'),
                          style: IconButton.styleFrom(
                            backgroundColor: AppColors.info.withValues(alpha: 0.1),
                            foregroundColor: AppColors.info,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Date filters
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: _selectFromDate,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      decoration: BoxDecoration(
                                        border: Border.all(color: context.picposMuted.withValues(alpha: 0.3)),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(PhosphorIconsBold.calendar, size: IconScale.small, color: context.picposMuted),
                                          const SizedBox(width: 8),
                                          Text(tr('من: {p0}/{p1}/{p2}', {'p0': state.fromDate.day, 'p1': state.fromDate.month, 'p2': state.fromDate.year}), style: const TextStyle(fontSize: FontScale.bodySmall)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: InkWell(
                                    onTap: _selectToDate,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      decoration: BoxDecoration(
                                        border: Border.all(color: context.picposMuted.withValues(alpha: 0.3)),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(PhosphorIconsBold.calendar, size: IconScale.small, color: context.picposMuted),
                                          const SizedBox(width: 8),
                                          Text(tr('إلى: {p0}/{p1}/{p2}', {'p0': state.toDate.day, 'p1': state.toDate.month, 'p2': state.toDate.year}), style: const TextStyle(fontSize: FontScale.bodySmall)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            // البند 7: البحث يذهب الآن إلى SQL. سابقاً كان
                            // `contains()` في الذاكرة فوق أحدث 500 فاتورة —
                            // فيفشل صامتاً على أي فاتورة أقدم.
                            TextField(
                              controller: _searchController,
                              decoration: InputDecoration(
                                hintText: tr('البحث برقم الفاتورة (رقمنا أو رقم المورد)...'),
                                prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.small),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              onChanged: (v) => ref
                                  .read(purchaseReturnProvider.notifier)
                                  .setInvoiceQuery(v),
                            ),
                            const SizedBox(height: 10),
                            // البند 7: فلترا المورد والصنف.
                            Row(
                              children: [
                                Expanded(
                                  child: _buildSupplierFilter(state.supplierId),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _buildProductFilter(state.productId),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Invoice list
                    Expanded(
                      child: _buildInvoiceList(state, notifier),
                    ),
                  ],
                ),
              ),
            ),

            const VerticalDivider(width: 1),

            // ── Right Panel: Return Details ──
            Expanded(
              flex: 3,
              child: buildReturnDetailsPanel(state, notifier),
            ),
          ],
        ),
      ),
    );
  }

  /// البند 7 — فلتر المورد. القائمة تُبنى من الموردين المعرَّفين فعلاً، عبر
  /// نفس المسار الذي تستعمله شاشة فاتورة المشتريات (`getSuppliers`) بدل
  /// استحداث مزوّد جديد.
  Widget _buildSupplierFilter(int? selected) {
    return FutureBuilder(
      future: ref.read(productRepositoryProvider).getSuppliers(),
      builder: (context, snapshot) {
        final suppliers = snapshot.data ?? const [];
        return DropdownButtonFormField<int?>(
          initialValue: selected,
          isExpanded: true,
          isDense: true,
          style: TextStyle(fontSize: FontScale.bodySmall, color: context.picposText),
          decoration: InputDecoration(
            hintText: tr('المورد'),
            prefixIcon: const Icon(PhosphorIconsBold.truck, size: IconScale.small),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          items: [
             DropdownMenuItem<int?>(
              value: null,
              child: Text(tr('كل الموردين'), style: const TextStyle(fontSize: FontScale.bodySmall)),
            ),
            for (final s in suppliers)
              DropdownMenuItem<int?>(
                value: s.id,
                child: Text(s.name,
                    style: const TextStyle(fontSize: FontScale.bodySmall),
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) =>
              ref.read(purchaseReturnProvider.notifier).setSupplierFilter(v),
        );
      },
    );
  }

  /// البند 7 — فلتر الصنف: «الصنف الموجود في جميع الفواتير».
  Widget _buildProductFilter(int? selected) {
    final productsAsync = ref.watch(allProductsProvider);
    return productsAsync.when(
      loading: () => const SizedBox(height: 40),
      error: (_, _) => const SizedBox(height: 40),
      data: (products) => DropdownButtonFormField<int?>(
        initialValue: selected,
        isExpanded: true,
        isDense: true,
        style: TextStyle(fontSize: FontScale.bodySmall, color: context.picposText),
        decoration: InputDecoration(
          hintText: tr('الصنف'),
          prefixIcon: const Icon(PhosphorIconsBold.package, size: IconScale.small),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        ),
        items: [
           DropdownMenuItem<int?>(
            value: null,
            child: Text(tr('كل الأصناف'), style: const TextStyle(fontSize: FontScale.bodySmall)),
          ),
          for (final p in products)
            DropdownMenuItem<int?>(
              value: p.id,
              child: Text(p.name,
                  style: const TextStyle(fontSize: FontScale.bodySmall),
                  overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) =>
            ref.read(purchaseReturnProvider.notifier).setProductFilter(v),
      ),
    );
  }

  Widget _buildInvoiceList(PurchaseReturnState state, PurchaseReturnNotifier notifier) {
    // البند 7: لا ترشيح في الذاكرة بعد الآن — كل الفلاتر نُفِّذت في SQL، فما
    // يصل هنا هو النتيجة الكاملة لا شريحة مبتورة منها.
    final invoices = state.invoices;

    // Day 11: unified loading / empty states via AppStateView.
    return AppStateView(
      isLoading: state.isLoading && invoices.isEmpty,
      isEmpty: invoices.isEmpty,
      emptyMessage: tr('لا توجد فواتير مشتريات في هذه الفترة'),
      emptyIcon: PhosphorIconsBold.receipt,
      child: ListView.builder(
      itemCount: invoices.length,
      itemBuilder: (ctx, index) {
        final invoice = invoices[index];
        final isSelected = state.selectedInvoice?.id == invoice.id;

        return Card(
          color: isSelected ? AppColors.primary.withValues(alpha: 0.1) : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: isSelected
                ? const BorderSide(color: AppColors.primary, width: 2)
                : BorderSide.none,
          ),
          child: ListTile(
            onTap: () => notifier.selectInvoice(invoice),
            leading: CircleAvatar(
              backgroundColor: isSelected ? AppColors.primary : AppColors.info.withValues(alpha: 0.1),
              child: Icon(PhosphorIconsBold.receipt, size: IconScale.action, color: isSelected ? Colors.white : AppColors.info),
            ),
            title: Text(
              '# ${invoice.invoiceNumber}',
              style: TextStyle(fontWeight: FontWeight.bold, color: isSelected ? AppColors.primary : null),
            ),
            subtitle: Text(
              '${invoice.invoiceDate.day}/${invoice.invoiceDate.month}/${invoice.invoiceDate.year}',
              style: const TextStyle(fontSize: FontScale.caption),
            ),
            trailing: Text(
              '${invoice.total.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        );
      },
    ), // ListView.builder
    ); // AppStateView
  }




  // ignore: unused_element
  double _calculateReturnTotal() {
    final state = ref.read(purchaseReturnProvider);
    if (state.invoiceItems.isEmpty) return 0;
    double total = 0;
    for (final item in state.invoiceItems) {
      final qty = state.returnQuantities[item.item.id] ?? 0;
      total += qty * item.item.unitCost;
    }
    return total;
  }
}
