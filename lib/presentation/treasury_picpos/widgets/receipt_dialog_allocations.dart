import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/providers.dart';
import '../screens/receipt_voucher_picpos_screen.dart' show voucherOpenInvoicesProvider;
import '../screens/voucher_allocation_guard.dart';
import '../screens/voucher_form_picpos.dart' show VoucherInvoiceOption;
import 'voucher_allocation_fifo.dart';
import '../../../services/voucher_allocation_save.dart';
import 'voucher_allocation_section.dart';

Widget receiptCalculationRow(String label, String value,
    {Color? color, bool isBold = false}) => Row(
  mainAxisAlignment: MainAxisAlignment.spaceBetween,
  children: [
    Text(label, style: TextStyle(fontSize: FontScale.bodySmall,
        fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
    Text('$value ${AppConstants.currencySymbolEn}', style: TextStyle(
        fontSize: FontScale.bodySmall, color: color,
        fontWeight: isBold ? FontWeight.bold : FontWeight.w600)),
  ],
);

Future<bool> finishReceiptDialogAllocations(
    BuildContext? context, AppDatabase db, ReceiptAllocationSave allocation) async {
  try {
    await recordReceiptAllocations(db, allocation);
    return true;
  } catch (error) {
    if (context != null && context.mounted) {
      Navigator.pop(context);
      AppToast.show(context, tr('حُفظ السند لكن تعذّر توزيع الفواتير: {p0}', {'p0': error}),
          type: ToastType.error);
    }
    return false;
  }
}

class ReceiptDialogAllocations {
  final _controllers = <String, TextEditingController>{};
  List<VoucherInvoiceOption> _invoices = [];
  int? _partyId;
  double? _amount;
  String? _invoiceSignature;
  bool ready = false;

  String _key(VoucherInvoiceOption invoice) => '${invoice.invoiceType}#${invoice.id}';
  TextEditingController controllerFor(VoucherInvoiceOption invoice) =>
      _controllers.putIfAbsent(_key(invoice), TextEditingController.new);

  String _signature(List<VoucherInvoiceOption> invoices) => invoices.map((invoice) =>
        '${_key(invoice)}:${invoice.date.microsecondsSinceEpoch}:${invoice.total}:${invoice.paid}').join('|');

  bool needsSynchronization(int partyId, double amount, List<VoucherInvoiceOption> invoices) =>
      _partyId != partyId || _amount != amount || _invoiceSignature != _signature(invoices);

  void synchronize(int partyId, double amount, List<VoucherInvoiceOption> invoices) {
    _partyId = partyId;
    _amount = amount;
    _invoiceSignature = _signature(invoices);
    _invoices = invoices;
    autoAllocate();
    ready = true;
  }

  void autoAllocate() {
    clear();
    final allocation = allocateVoucherFifo(_invoices, _amount ?? 0);
    for (final row in allocation.rows) {
      final invoice = _invoices.firstWhere((invoice) =>
          invoice.invoiceType == row.invoiceType && invoice.id == row.invoiceId);
      controllerFor(invoice).text = row.amount.toStringAsFixed(AppConstants.decimalPlaces);
    }
  }

  void clear() {
    for (final controller in _controllers.values) {
      controller.clear();
    }
  }

  List<VoucherAllocationGuardRow> get rows => [
    for (final invoice in _invoices)
      if ((double.tryParse(controllerFor(invoice).text) ?? 0) > 0)
        (invoiceType: invoice.invoiceType, invoiceId: invoice.id,
         amount: double.parse(controllerFor(invoice).text)),
  ];

  double get total => rows.fold(0, (sum, row) => sum + row.amount);

  ReceiptAllocationSave prepare({
    required int partyId,
    required int safeId,
    required int? userId,
    required double amount,
    required String method,
    required String voucherNumber,
    required int voucherRowId,
  }) {
    if (!ready || _partyId != partyId || _amount != amount) {
      throw StateError(tr('انتظر تحميل الفواتير المفتوحة قبل الحفظ.'));
    }
    for (final invoice in _invoices) {
      final entered = controllerFor(invoice).text.trim();
      if (entered.isEmpty) continue;
      final amount = double.tryParse(entered);
      if (amount == null || !amount.isFinite || amount < 0) {
        throw StateError(tr('أدخل مبلغ تخصيص صحيحاً غير سالب.'));
      }
    }
    return ReceiptAllocationSave(
      voucherRowId: voucherRowId, voucherNumber: voucherNumber,
      date: DateTime.now(), amount: amount, method: method,
      safeId: safeId, partyId: partyId, userId: userId, allocations: rows,
    );
  }

  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
  }
}

class ReceiptDialogAllocationSection extends ConsumerStatefulWidget {
  const ReceiptDialogAllocationSection({super.key, required this.partyId,
      required this.amount, required this.allocations});
  final int partyId;
  final double amount;
  final ReceiptDialogAllocations allocations;

  @override
  ConsumerState<ReceiptDialogAllocationSection> createState() => _ReceiptDialogAllocationSectionState();
}

class _ReceiptDialogAllocationSectionState extends ConsumerState<ReceiptDialogAllocationSection> {
  bool expanded = true;

  @override
  Widget build(BuildContext context) {
    final invoices = ref.watch(voucherOpenInvoicesProvider((partyId: widget.partyId, supplier: false)));
    return invoices.when(
      loading: () { widget.allocations.ready = false; return const LinearProgressIndicator(); },
      error: (error, stack) { widget.allocations.ready = false; return Text('$error'); },
      data: (openInvoices) {
        final state = widget.allocations;
        if (state.needsSynchronization(widget.partyId, widget.amount, openInvoices)) {
          state.ready = false;
          final partyId = widget.partyId;
          final amount = widget.amount;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || widget.partyId != partyId || widget.amount != amount) return;
            setState(() => state.synchronize(partyId, amount, openInvoices));
          });
          return const LinearProgressIndicator();
        }
        state.ready = true;
        return VoucherAllocationSection(
          invoices: openInvoices, partySelected: true, partyLabel: tr('العميل'),
          accent: AppColors.success, expanded: expanded, allocatedTotal: state.total,
          controllerFor: state.controllerFor,
          onToggle: () => setState(() => expanded = !expanded),
          onChanged: () => setState(() {}),
          showTotal: true,
          unallocated: (widget.amount - state.total).clamp(0, double.infinity),
          actions: [
            TextButton(onPressed: () => setState(state.autoAllocate), child: Text(tr('توزيع تلقائي على الأقدم'))),
            TextButton(onPressed: () => setState(state.clear), child: Text(tr('تصفير'))),
          ],
        );
      },
    );
  }
}
