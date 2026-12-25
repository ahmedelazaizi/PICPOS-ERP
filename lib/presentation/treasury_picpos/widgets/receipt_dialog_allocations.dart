import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/providers.dart';
import '../screens/receipt_voucher_picpos_screen.dart' show voucherOpenInvoicesProvider;
import '../screens/voucher_allocation_guard.dart';
import '../screens/voucher_form_picpos.dart' show VoucherInvoiceOption;
import '../../../services/voucher_allocation_reply.dart';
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

/// رسالةُ الحفظ [saved]، ومعها على جهاز العميل ما لم يوزّعه المضيف، أو أنّ السند
/// ينتظر الاتصال.
void showVoucherSaved(BuildContext context, String saved,
    {VoucherAllocationReply? allocation, bool queued = false}) {
  final notice = queued
      ? tr('لم يصل السند الجهاز الرئيسي بعد: هو في قائمة الإرسال، ويُوزَّع على الفواتير حين يصل.')
      : allocation?.notice;
  AppToast.show(context, notice == null ? saved : '$saved — $notice',
      type: notice == null ? ToastType.success : ToastType.warning);
}

/// يجهّز توزيعَ سند الصرف من الحوار ويفحصه على المفتوح الآن، قبل أيّ كتابة.
Future<ReceiptAllocationSave> prepareSupplierAllocations(
    WidgetRef ref, ReceiptDialogAllocations state, {required int partyId,
    required int? safeId, required double amount, required String method}) async {
  // سندُ الشيك بلا خزنة، وصفُّ الدفعة يلزمه خزنةٌ يُنسَب إليها.
  final paymentSafeId = safeId ?? ref.read(scopedSafesProvider).value?.firstOrNull?.id;
  if (paymentSafeId == null) throw StateError(tr('الرجاء اختيار الخزينة'));
  final allocation = state.prepare(
    partyId: partyId, safeId: paymentSafeId,
    userId: ref.read(authProvider).user?.id, amount: amount, method: method,
    voucherNumber: '', voucherRowId: 0, supplier: true,
  );
  await preflightReceiptAllocations(
      ref.read(treasuryRepositoryProvider), allocation.preflight);
  return allocation;
}

class ReceiptDialogAllocations {
  ReceiptDialogAllocations([this._firstInvoiceId]);

  /// الفاتورةُ التي فُتح السندُ من زرّها؛ تُنسى حين يُطلَب «الأقدم».
  int? _firstInvoiceId;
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
    final allocation = allocateVoucherFifo(_invoices, _amount ?? 0,
        firstInvoiceId: _firstInvoiceId);
    for (final row in allocation.rows) {
      final invoice = _invoices.firstWhere((invoice) =>
          invoice.invoiceType == row.invoiceType && invoice.id == row.invoiceId);
      controllerFor(invoice).text = row.amount.toStringAsFixed(AppConstants.decimalPlaces);
    }
  }

  void allocateOldestFirst() {
    _firstInvoiceId = null;
    autoAllocate();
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
    bool supplier = false,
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
      supplier: supplier,
    );
  }

  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
  }
}

/// لوحُ التوزيع بحالته وأزراره — يشترك فيه الحواران والسندُ الكامل.
class VoucherAllocationEditor extends StatelessWidget {
  const VoucherAllocationEditor({super.key, required this.state,
      required this.invoices, required this.amount, required this.partySelected,
      required this.partyLabel, required this.accent, required this.expanded,
      required this.onToggle, required this.onChanged});
  final ReceiptDialogAllocations state;
  final List<VoucherInvoiceOption> invoices;
  final double amount;
  final bool partySelected;
  final String partyLabel;
  final Color accent;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onChanged;

  void _run(VoidCallback action) {
    action();
    onChanged();
  }

  @override
  Widget build(BuildContext context) => VoucherAllocationSection(
    invoices: invoices, partySelected: partySelected, partyLabel: partyLabel,
    accent: accent, expanded: expanded, allocatedTotal: state.total,
    controllerFor: state.controllerFor, onToggle: onToggle, onChanged: onChanged,
    showTotal: true,
    unallocated: partySelected ? (amount - state.total).clamp(0, double.infinity) : null,
    actions: [
      if (invoices.isNotEmpty) ...[
        TextButton(onPressed: () => _run(state.allocateOldestFirst), child: Text(tr('توزيع تلقائي على الأقدم'))),
        TextButton(onPressed: () => _run(state.clear), child: Text(tr('تصفير'))),
      ],
    ],
  );
}

/// لا توزيعَ لهذا السند، ويُقال لماذا.
class VoucherOnAccountNotice extends StatelessWidget {
  const VoucherOnAccountNotice(this.message, {super.key});


  /// نوعُ السند ليس تحصيلاً من عميل ولا دفعاً لمورد، والطرفُ ما زال عليه.
  static String get otherCategory => tr('هذا النوع يُحفظ على حساب الطرف بلا توزيع على الفواتير.');

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(key: const Key('voucher_on_account_notice'), children: [
      const Icon(PhosphorIconsBold.info, size: IconScale.compact, color: AppColors.warning),
      const SizedBox(width: 6),
      Expanded(child: Text(message, style: const TextStyle(fontSize: FontScale.caption))),
    ]),
  );
}

/// قسمُ التوزيع في حواري القبض والصرف: التوزيعُ، أو سببُ غيابه.
class ReceiptDialogAllocationSection extends ConsumerStatefulWidget {
  const ReceiptDialogAllocationSection({super.key, required this.partyId,
      required this.amount, required this.allocations,
      this.allocatable = true, this.supplier = false});
  final int? partyId;
  final double amount;
  final ReceiptDialogAllocations allocations;
  final bool allocatable;
  final bool supplier;

  @override
  ConsumerState<ReceiptDialogAllocationSection> createState() => _ReceiptDialogAllocationSectionState();
}

class _ReceiptDialogAllocationSectionState extends ConsumerState<ReceiptDialogAllocationSection> {
  bool expanded = true;

  @override
  Widget build(BuildContext context) {
    final partyId = widget.partyId;
    if (partyId == null) return const SizedBox.shrink();
    if (!widget.allocatable) {
      return VoucherOnAccountNotice(VoucherOnAccountNotice.otherCategory);
    }

    if (widget.amount <= 0) return const SizedBox.shrink();
    final invoices = ref.watch(voucherOpenInvoicesProvider((partyId: partyId, supplier: widget.supplier)));
    return invoices.when(
      loading: () { widget.allocations.ready = false; return const LinearProgressIndicator(); },
      error: (error, stack) { widget.allocations.ready = false; return Text('$error'); },
      data: (openInvoices) {
        final state = widget.allocations;
        if (state.needsSynchronization(partyId, widget.amount, openInvoices)) {
          state.ready = false;
          final amount = widget.amount;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || widget.partyId != partyId || widget.amount != amount) return;
            setState(() => state.synchronize(partyId, amount, openInvoices));
          });
          return const LinearProgressIndicator();
        }
        state.ready = true;
        return VoucherAllocationEditor(
          state: state, invoices: openInvoices, amount: widget.amount,
          partySelected: true,
          partyLabel: widget.supplier ? tr('المورد') : tr('العميل'),
          accent: widget.supplier ? AppColors.error : AppColors.success,
          expanded: expanded,
          onToggle: () => setState(() => expanded = !expanded),
          onChanged: () => setState(() {}),
        );
      },
    );
  }
}
