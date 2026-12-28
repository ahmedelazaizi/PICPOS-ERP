import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'dart:ui' as ui;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_state_view.dart';
import 'quotations_controller.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/providers.dart';
import '../../../services/invoice_generator.dart';
import '../../../services/server_rejected_exception.dart' show serverRejectionOf;
import '../../../domain/entities/quotation_entity.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../sales_invoices_picpos/quotation_panel.dart';

class QuotationsTab extends ConsumerStatefulWidget {
  final void Function(QuotationEntity)? onEditQuotation;
  final void Function(QuotationEntity)? onConvertQuotation;

  const QuotationsTab({
    super.key,
    this.onEditQuotation,
    this.onConvertQuotation,
  });

  @override
  ConsumerState<QuotationsTab> createState() => _QuotationsTabState();
}

class _QuotationsTabState extends ConsumerState<QuotationsTab> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      final state = ref.read(quotationsControllerProvider);
      if (!state.isLoading && state.hasMore) {
        ref.read(quotationsControllerProvider.notifier).loadQuotations(refresh: true);
      }
    }
  }

  int? _selectedId;

  void _print(QuotationEntity loaded) {
    InvoiceGenerator.printSalesInvoice(
      invoiceNumber: loaded.quotationNumber,
      date: loaded.quotationDate,
      customerName: loaded.customerName,
      items: loaded.items
          .map(
            (i) => InvoiceItem(
              name: i.productName ?? tr('صنف غير معروف'),
              quantity: i.quantity,
              price: i.unitPrice,
              total: i.total,
            ),
          )
          .toList(),
      subtotal: loaded.subtotal,
      discount: loaded.discount,
      tax: loaded.tax,
      total: loaded.total,
      paid: 0,
      notes: loaded.notes, // ADDED: Pass quotation notes
      title: tr('عرض سعر'),
      db: ref.read(databaseProvider),
    );
  }

  Future<void> _delete(QuotationEntity loaded) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title:  Text(tr('حذف عرض سعر')),
        content: Text(
          tr('هل أنت متأكد من حذف عرض السعر رقم {p0}؟', {'p0': loaded.quotationNumber}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:  Text(tr('إلغاء')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child:  Text(tr('حذف')),
          ),
        ],
      ),
    );
    if (confirm == true) {
      try {
        await ref
            .read(quotationsRepositoryProvider)
            .deleteQuotationAndItems(loaded.id);
      } catch (e) {
        if (mounted) {
          AppToast.show(
            context,
            tr('خطأ: {e}', {'e': serverRejectionOf(e)?.message ?? e}),
            type: ToastType.error,
          );
        }
        return;
      }
      if (!mounted) return;
      ref
          .read(quotationsControllerProvider.notifier)
          .loadQuotations(refresh: true);
      AppToast.show(
        context,
        tr('تم حذف عرض السعر بنجاح'),
        type: ToastType.success,
      );
    }
  }
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(quotationsControllerProvider);
    final controller = ref.read(quotationsControllerProvider.notifier);

    return Column(
      children: [
        // Filters
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              // Search
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: tr('بحث برقم العرض أو اسم العميل...'),
                    prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    isDense: true,
                  ),
                  onChanged: (val) => controller.updateSearchQuery(val),
                ),
              ),
              const SizedBox(width: 12),
              // Date Range
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(PhosphorIconsBold.calendarBlank),
                  label: Text(
                    state.dateRange != null
                        ? '${state.dateRange!.start.day}/${state.dateRange!.start.month} - ${state.dateRange!.end.day}/${state.dateRange!.end.month}'
                        : tr('تاريخ'),
                  ),
                  onPressed: () async {
                    final range = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                      initialDateRange: state.dateRange,
                      builder: (context, child) {
                        return Directionality(
                          textDirection: ui.TextDirection.rtl,
                          child: Theme(
                            data: Theme.of(context).copyWith(
                              colorScheme: const ColorScheme.light(
                                primary: AppColors.primary,
                              ),
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 450,
                                  maxHeight: 600,
                                ),
                                child: child!,
                              ),
                            ),
                          ),
                        );
                      },
                    );
                    if (range != null) {
                      controller.updateDateRange(range);
                    }
                  },
                ),
              ),
              if (state.dateRange != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(PhosphorIconsBold.x, size: IconScale.small),
                  tooltip: tr('إلغاء فلتر التاريخ'),
                  onPressed: () => controller.updateDateRange(null),
                ),
              ],
              const SizedBox(width: 12),
              // Status Filter
              SegmentedButton<String>(
                segments:  [
                  ButtonSegment(value: 'all', label: Text(tr('الكل'))),
                  ButtonSegment(value: 'draft', label: Text(tr('مسودة'))),
                  ButtonSegment(value: 'converted', label: Text(tr('محول'))),
                ],
                selected: {state.statusFilter},
                onSelectionChanged: (Set<String> newSelection) {
                  controller.updateStatusFilter(newSelection.first);
                },
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
              ),
            ],
          ),
        ),

        // Data Table — Day 11: unified state via AppStateView.
        Expanded(
          child: AppStateView(
            isLoading: state.isLoading && state.quotations.isEmpty,
            isEmpty: state.quotations.isEmpty,
            emptyMessage: tr('لا توجد عروض أسعار'),
            emptyIcon: PhosphorIconsBold.fileText,
            loadingItemCount: 10,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              // B1: القائمةُ ولوحةُ العرض المختار.
              child: _buildListAndPanel(state),
            ),
          ), // AppStateView
        ), // Expanded
      ],
    );
  }

  Widget _buildListAndPanel(QuotationsState state) {
    if (state.quotations.isEmpty) return const SizedBox.shrink();
    final selected =
        state.quotations.where((q) => q.id == _selectedId).firstOrNull ??
            state.quotations.first;
    return PicPosSplitLayout(
      list: PicPosListBox(
        child: ListView.builder(
          controller: _scrollController,
          itemCount: state.quotations.length + (state.isLoading ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == state.quotations.length) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ),
              );
            }
            final quotation = state.quotations[index];
            return QuotationRow(
              quotation: quotation,
              selected: quotation.id == selected.id,
              onTap: () => setState(() => _selectedId = quotation.id),
            );
          },
        ),
      ),
      // مفتاحُ الكائن: إعادةُ تحميل القائمة تُعيد قراءةَ التفاصيل.
      panel: QuotationPanel(
        key: ObjectKey(selected),
        quotationId: selected.id,
        number: selected.quotationNumber,
        onPrint: _print,
        onDelete: _delete,
        onEdit: widget.onEditQuotation,
        onConvert: widget.onConvertQuotation,
      ),
    );
  }
}
